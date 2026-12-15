// codesign --keychain accepts a file keychain. Opening it directly keeps it
// out of the user's default keychain and keychain search list.
import Foundation
import Security

let folder = URL(fileURLWithPath:CommandLine.arguments[1], isDirectory:true)
let keychain = folder.appendingPathComponent("Huh.keychain").path
let secret = try Data(contentsOf:folder.appendingPathComponent("unlock"))
guard secret.count == 64 else { throw CocoaError(.fileReadCorruptFile) }
var ref: SecKeychain?
let status: OSStatus = secret.withUnsafeBytes { bytes in
    if CommandLine.arguments[2] == "create" {
        return SecKeychainCreate(keychain, UInt32(bytes.count), bytes.baseAddress, false, nil, &ref)
    }
    let result = SecKeychainOpen(keychain, &ref)
    guard result == errSecSuccess else { return result }
    return SecKeychainUnlock(ref, UInt32(bytes.count), bytes.baseAddress, true)
}
if status != errSecSuccess { throw NSError(domain:NSOSStatusErrorDomain,code:Int(status)) }
