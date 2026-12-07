//
//  TranslationTests.swift
//  RockshotTests
//
//  Snip to Translate core: engine resolution, line segmentation, remote provider.
//

import XCTest
@testable import Rockshot

@MainActor
final class TranslationEngineResolverTests: XCTestCase {
  private func makeModel(id: UUID = UUID()) -> CustomOCRModel {
    CustomOCRModel(id: id, name: "Endpoint", baseURL: "https://api.example.com", modelIdentifier: "m")
  }

  private func store(_ models: [CustomOCRModel], in defaults: UserDefaults) throws {
    defaults.set(try JSONEncoder().encode(models), forKey: PreferencesKeys.ocrCustomModels)
  }

  func testDefaultsToAppleOnSupportedSystem() {
    let resolver = TranslationEngineResolver(defaults: UserDefaultsFactory.make(), isAppleTranslationSupported: true)
    XCTAssertEqual(resolver.storedSelection(), .builtIn)
    XCTAssertEqual(resolver.resolve(), .apple)
  }

  func testAppleUnavailableBeforeMacOS15() {
    let resolver = TranslationEngineResolver(defaults: UserDefaultsFactory.make(), isAppleTranslationSupported: false)
    XCTAssertEqual(resolver.resolve(), .unavailable(.requiresMacOS15))
  }

  func testAppleUnavailableDoesNotFallBackToEndpoint() throws {
    let defaults = UserDefaultsFactory.make()
    try store([makeModel()], in: defaults)
    let resolver = TranslationEngineResolver(defaults: defaults, isAppleTranslationSupported: false)
    XCTAssertEqual(resolver.resolve(), .unavailable(.requiresMacOS15))
    XCTAssertNotNil(resolver.firstAvailableEndpoint())
  }

  func testCustomSelectionResolvesToEndpointOnAnySystem() throws {
    let defaults = UserDefaultsFactory.make()
    let model = makeModel()
    try store([model], in: defaults)
    let resolver = TranslationEngineResolver(defaults: defaults, isAppleTranslationSupported: false)
    resolver.store(.custom(model.id))
    XCTAssertEqual(resolver.resolve(), .remote(.endpoint(model)))
  }

  func testMissingEndpointCanonicalizesToBuiltIn() {
    let defaults = UserDefaultsFactory.make()
    let resolver = TranslationEngineResolver(defaults: defaults, isAppleTranslationSupported: true)
    resolver.store(.custom(UUID()))
    XCTAssertEqual(resolver.resolve(), .apple)
    XCTAssertEqual(defaults.string(forKey: PreferencesKeys.translateSelectedEngine), "builtin")
  }

  func testTargetLanguageUnsetUntilChosen() {
    let defaults = UserDefaultsFactory.make()
    XCTAssertNil(TranslationLanguage.storedTarget(defaults: defaults))
    TranslationLanguage.storeTarget(TranslationLanguage(identifier: "vi"), defaults: defaults)
    XCTAssertEqual(TranslationLanguage.storedTarget(defaults: defaults)?.identifier, "vi")
  }

  func testUnknownStoredTargetReadsAsUnset() {
    let defaults = UserDefaultsFactory.make()
    defaults.set("xx-unknown", forKey: PreferencesKeys.translateTargetLanguage)
    XCTAssertNil(TranslationLanguage.storedTarget(defaults: defaults))
  }
}

final class TranslationTextSegmentsTests: XCTestCase {
  func testKeepsParagraphAndLineLayout() {
    let segments = TranslationTextSegments(text: "First paragraph.\n\nItem one\nItem two")
    XCTAssertEqual(segments.translatableTexts, ["First paragraph.", "Item one", "Item two"])
    XCTAssertEqual(segments.rebuilt(with: ["A", "B", "C"]), "A\n\nB\nC")
  }

  func testTrimsLinesAndNormalizesCRLF() {
    let segments = TranslationTextSegments(text: "  Hello \r\n\r\n World")
    XCTAssertEqual(segments.translatableTexts, ["Hello", "World"])
    XCTAssertEqual(segments.rebuilt(with: ["Xin chào", "Thế giới"]), "Xin chào\n\nThế giới")
  }

  func testMissingTranslationsKeepOriginalLines() {
    let segments = TranslationTextSegments(text: "One\nTwo")
    XCTAssertEqual(segments.rebuilt(with: ["Một"]), "Một\nTwo")
  }

  func testWhitespaceOnlyIsEmpty() {
    XCTAssertTrue(TranslationTextSegments(text: " \n\n ").isEmpty)
    XCTAssertTrue(TranslationTextSegments(text: "").isEmpty)
  }
}

final class RemoteTranslationProviderTests: XCTestCase {
  private let model = CustomOCRModel(
    id: UUID(uuidString: "00000000-0000-0000-0000-000000000077")!,
    name: "Endpoint",
    baseURL: "https://api.example.com/v1",
    modelIdentifier: "gpt-test"
  )

  private func completion(_ content: String) -> Data {
    try! JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": content]]]])
  }

  func testSendsTextOnlyPromptWithTargetLanguage() async throws {
    let session = MockURLSession { _ in MockURLSession.makeResponse(statusCode: 200, data: self.completion(" Xin chào \n")) }
    let provider = RemoteTranslationProvider(model: model, keychainStore: FakeOCRKeychainStore(), session: session)

    let output = try await provider.translate("Hello", to: TranslationLanguage(identifier: "vi"))

    XCTAssertEqual(output, "Xin chào")
    let request = try XCTUnwrap(session.requests.first)
    XCTAssertEqual(request.url?.absoluteString, "https://api.example.com/v1/chat/completions")
    let body = try XCTUnwrap(request.httpBody)
    let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
    XCTAssertEqual(json["model"] as? String, "gpt-test")
    let messages = try XCTUnwrap(json["messages"] as? [[String: Any]])
    XCTAssertEqual(messages.count, 2)
    XCTAssertEqual(messages[0]["role"] as? String, "system")
    let systemContent = try XCTUnwrap(messages[0]["content"] as? String)
    XCTAssertTrue(systemContent.contains("Vietnamese"))
    XCTAssertEqual(messages[1]["role"] as? String, "user")
    XCTAssertEqual(messages[1]["content"] as? String, "Hello", "user message must carry only source text")
  }

  func testFallsBackToSingleUserMessageWhenServerRejectsSystemRoleWithHTTP400() async throws {
    var callCount = 0
    let session = MockURLSession { _ in
      callCount += 1
      if callCount == 1 {
        return MockURLSession.makeResponse(statusCode: 400, data: Data("system role unsupported".utf8))
      }
      return MockURLSession.makeResponse(statusCode: 200, data: self.completion("<text>\nXin chào\n</text>"))
    }
    let provider = RemoteTranslationProvider(model: model, keychainStore: FakeOCRKeychainStore(), session: session)

    let output = try await provider.translate("Hello", to: TranslationLanguage(identifier: "vi"))

    XCTAssertEqual(output, "Xin chào")
    XCTAssertEqual(session.requests.count, 2)
    let fallbackBody = try XCTUnwrap(session.requests[1].httpBody)
    let fallbackJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: fallbackBody) as? [String: Any])
    let fallbackMessages = try XCTUnwrap(fallbackJSON["messages"] as? [[String: Any]])
    XCTAssertEqual(fallbackMessages.count, 1)
    XCTAssertEqual(fallbackMessages[0]["role"] as? String, "user")
    let fallbackPrompt = try XCTUnwrap(fallbackMessages[0]["content"] as? String)
    XCTAssertTrue(fallbackPrompt.contains("Vietnamese"))
    XCTAssertTrue(fallbackPrompt.contains("<text>\nHello\n</text>"))
  }

  func testStripsAccidentalTextWrapperTags() async throws {
    let session = MockURLSession { _ in MockURLSession.makeResponse(statusCode: 200, data: self.completion("  <text>  你好世界  </text>  ")) }
    let provider = RemoteTranslationProvider(model: model, keychainStore: FakeOCRKeychainStore(), session: session)

    let output = try await provider.translate("Hello world", to: TranslationLanguage(identifier: "zh-Hans"))
    XCTAssertEqual(output, "你好世界")
  }

  func testEmptyCompletionIsInvalidResponse() async {
    let session = MockURLSession { _ in MockURLSession.makeResponse(statusCode: 200, data: self.completion("  ")) }
    let provider = RemoteTranslationProvider(model: model, keychainStore: FakeOCRKeychainStore(), session: session)
    do {
      _ = try await provider.translate("Hello", to: TranslationLanguage(identifier: "vi"))
      XCTFail("expected error")
    } catch {
      XCTAssertEqual(error as? RemoteOCRError, .invalidResponse)
    }
  }

  func testUnauthorizedMapsToTypedError() async {
    let session = MockURLSession { _ in MockURLSession.makeResponse(statusCode: 401) }
    let provider = RemoteTranslationProvider(model: model, keychainStore: FakeOCRKeychainStore(), session: session)
    do {
      _ = try await provider.translate("Hello", to: TranslationLanguage(identifier: "vi"))
      XCTFail("expected error")
    } catch {
      XCTAssertEqual(error as? RemoteOCRError, .unauthorized)
    }
  }
}
