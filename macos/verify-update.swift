import Foundation
import CryptoKit

let args = CommandLine.arguments
let info = try Data(contentsOf: URL(fileURLWithPath: args[1]))
let archive = try Data(contentsOf: URL(fileURLWithPath: args[2]), options: .mappedIfSafe)
let dict = try PropertyListSerialization.propertyList(from: info, format: nil) as? [String:Any]
guard let raw = dict?["SUPublicEDKey"] as? String, let bytes = Data(base64Encoded: raw),
      let signature = Data(base64Encoded: args[3]),
      try Curve25519.Signing.PublicKey(rawRepresentation: bytes).isValidSignature(signature, for: archive)
else {
    fputs("Update signature does not match the embedded public key.\n", stderr)
    exit(1)
}
