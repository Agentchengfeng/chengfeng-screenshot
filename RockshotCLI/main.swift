//
//  main.swift
//  rockshot
//
//  The `rockshot` command line tool, embedded at Rockshot.app/Contents/Helpers.
//  All commands live in Packages/RockshotCLIKit (RockshotCLICore).
//

import RockshotCLICore

await RockshotCommand.execute()
