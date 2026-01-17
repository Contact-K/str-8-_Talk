import Foundation
import CryptoKit

class CryptoManager {
    static let shared = CryptoManager()
    
    // デバイス固有の秘密鍵と公開鍵
    private var privateKey: Curve25519.Signing.PrivateKey
    private(set) var publicKey: Curve25519.Signing.PublicKey
    
    // 公開鍵のキャッシュ（ピアID → 公開鍵）
    private var peerPublicKeys: [String: Curve25519.Signing.PublicKey] = [:]
    
    private init() {
        // キーチェーンから秘密鍵を読み込むか、新規作成
        if let savedKeyData = KeychainManager.loadPrivateKey() {
            do {
                self.privateKey = try Curve25519.Signing.PrivateKey(rawRepresentation: savedKeyData)
                self.publicKey = privateKey.publicKey
                print("✅ 秘密鍵を読み込みました")
            } catch {
                // 読み込み失敗時は新規作成
                self.privateKey = Curve25519.Signing.PrivateKey()
                self.publicKey = privateKey.publicKey
                KeychainManager.savePrivateKey(privateKey.rawRepresentation)
                print("⚠️ 秘密鍵の読み込み失敗、新規作成しました")
            }
        } else {
            // 新規作成
            self.privateKey = Curve25519.Signing.PrivateKey()
            self.publicKey = privateKey.publicKey
            KeychainManager.savePrivateKey(privateKey.rawRepresentation)
            print("✅ 新しい秘密鍵を作成しました")
        }
    }
    
    // MARK: - 署名機能
    
    /// メッセージに署名する
    func signMessage(_ message: String) -> Data? {
        guard let messageData = message.data(using: .utf8) else { return nil }
        do {
            let signature = try privateKey.signature(for: messageData)
            return signature
        } catch {
            print("❌ 署名エラー: \(error)")
            return nil
        }
    }
    
    /// 署名を検証する
    func verifySignature(_ signature: Data, for message: String, publicKeyData: Data) -> Bool {
        guard let messageData = message.data(using: .utf8) else { return false }
        do {
            let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: publicKeyData)
            return publicKey.isValidSignature(signature, for: messageData)
        } catch {
            print("❌ 署名検証エラー: \(error)")
            return false
        }
    }
    
    // MARK: - 公開鍵管理
    
    /// 公開鍵を文字列形式で取得
    func getPublicKeyString() -> String {
        publicKey.rawRepresentation.base64EncodedString()
    }
    
    /// ピアの公開鍵を登録
    func registerPeerPublicKey(_ publicKeyData: Data, for peerID: String) {
        do {
            let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: publicKeyData)
            peerPublicKeys[peerID] = publicKey
            print("✅ ピア \(peerID) の公開鍵を登録")
        } catch {
            print("❌ 公開鍵の登録エラー: \(error)")
        }
    }
    
    /// ピアの公開鍵を取得
    func getPeerPublicKey(for peerID: String) -> Curve25519.Signing.PublicKey? {
        return peerPublicKeys[peerID]
    }
    
    // MARK: - 暗号化（オプション：より強固な暗号化が必要な場合）
    
    /// メッセージを暗号化（共有秘密鍵を使用）
    func encryptMessage(_ message: String, for peerPublicKeyData: Data) -> Data? {
        guard let messageData = message.data(using: .utf8) else { return nil }
        do {
            let peerPublicKey = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: peerPublicKeyData)
            let privateKeyForEncryption = Curve25519.KeyAgreement.PrivateKey()
            let sharedSecret = try privateKeyForEncryption.sharedSecretFromKeyAgreement(with: peerPublicKey)
            
            let symmetricKey = sharedSecret.hkdfDerivedSymmetricKey(
                using: SHA256.self,
                salt: Data(),
                sharedInfo: Data(),
                outputByteCount: 32
            )
            
            let sealedBox = try AES.GCM.seal(messageData, using: symmetricKey)
            return sealedBox.combined
        } catch {
            print("❌ 暗号化エラー: \(error)")
            return nil
        }
    }
    
    /// 暗号化されたデータを復号する
    /// - Parameters:
    ///   - encryptedData: 受信した暗号化データ
    ///   - key: 共通鍵 (本来はECDH等で共有した鍵を使いますが、ここではデモ用に固定または生成した鍵を想定)
    func decryptMessage(_ encryptedData: Data, using key: SymmetricKey) -> Data? {
        do {
            // AES.GCMの封筒(SealedBox)として読み込む
            let sealedBox = try AES.GCM.SealedBox(combined: encryptedData)
            // 開封（復号）
            let decryptedData = try AES.GCM.open(sealedBox, using: key)
            return decryptedData
        } catch {
            print("❌ 復号化失敗: \(error.localizedDescription)")
            return nil
        }
    }
}

// MARK: - Keychain Manager

class KeychainManager {
    private static let service = "com.kairanban.151E"
    private static let account = "devicePrivateKey"
    
    /// 秘密鍵を保存
    static func savePrivateKey(_ keyData: Data) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: keyData
        ]
        
        // 既存のキーを削除
        SecItemDelete(query as CFDictionary)
        
        // 新しいキーを保存
        let status = SecItemAdd(query as CFDictionary, nil)
        if status == errSecSuccess {
            print("✅ 秘密鍵をキーチェーンに保存")
        } else {
            print("❌ 秘密鍵の保存エラー: \(status)")
        }
    }
    
    /// 秘密鍵を読み込み
    static func loadPrivateKey() -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true
        ]
        
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        
        if status == errSecSuccess {
            return result as? Data
        } else {
            return nil
        }
    }
    
    /// 秘密鍵を削除
    static func deletePrivateKey() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        
        SecItemDelete(query as CFDictionary)
        print("🗑️ 秘密鍵を削除")
    }
}
