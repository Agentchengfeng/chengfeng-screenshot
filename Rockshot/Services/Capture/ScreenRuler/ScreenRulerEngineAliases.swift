//
//  ScreenRulerEngineAliases.swift
//  Rockshot
//
//  The measurement engine lives in the RockshotMeasureCore package so the `rockshot` CLI can use
//  it too. These names keep the Screen Ruler code reading as before.
//

import RockshotMeasureCore

typealias ScreenRulerRaster = MeasureRaster
typealias ScreenRulerEdgeScanner = MeasureEdgeScanner
typealias ScreenRulerSpan = MeasureSpan
typealias ScreenRulerPixelRect = MeasurePixelRect
typealias ScreenRulerAxis = MeasureAxis
typealias ScreenRulerUnit = MeasureUnit
typealias ScreenRulerFormatter = MeasureFormatter
typealias ScreenRulerMeasurement = PixelMeasurement
