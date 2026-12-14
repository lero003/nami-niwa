import Darwin
import Foundation

// Replace only bundles produced by this project. A failed build leaves the old bundle intact.
let source = URL(fileURLWithPath: CommandLine.arguments[1])
let target = URL(fileURLWithPath: CommandLine.arguments[2])
let manager = FileManager.default
let exists = manager.fileExists(atPath: target.path)
if exists {
    guard target.pathExtension == source.pathExtension,
          try target.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true,
          let expected = Bundle(url: source)?.bundleIdentifier,
          Bundle(url: target)?.bundleIdentifier == expected else {
        throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: target.path])
    }
}
guard renamex_np(source.path, target.path, UInt32(exists ? RENAME_SWAP : RENAME_EXCL)) == 0 else {
    perror("Install bundle")
    exit(1)
}
