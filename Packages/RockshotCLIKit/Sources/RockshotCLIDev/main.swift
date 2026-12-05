//
//  main.swift
//  rockshot-dev
//
//  Development-only entry point: `swift run rockshot-dev <command>`. Point it at
//  a Debug build with ROCKSHOT_APP_PATH=/path/to/Rockshot.app.
//

import RockshotCLICore

await RockshotCommand.execute()
