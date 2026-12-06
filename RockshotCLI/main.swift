//
//  main.swift
//  rockshot
//
//  The `rockshot` command line tool, embedded at Rockshot.app/Contents/Helpers.
//  All commands live in Packages/RockshotCLIKit (RockshotCLICore).
//

import RockshotCLICore

if CommandLine.arguments.dropFirst().first == "--internal-vision-ocr-daemon" {
  VisionOCRDaemon.run()
} else {
  await RockshotCommand.execute()
}
