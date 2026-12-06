package cn.agentmonitor.agent_monitor

import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.Signature
import java.security.spec.ECGenParameterSpec

internal object PairingIdentity : MethodChannel.MethodCallHandler {
    private val fingerprint = Regex("[0-9a-f]{64}")

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "sign") {
            result.notImplemented()
            return
        }
        val pin = call.argument<String>("pin")
        val code = call.argument<String>("code")
        if (pin == null || !fingerprint.matches(pin) || code.isNullOrEmpty()) {
            result.error("invalid_invitation", null, null)
            return
        }
        try {
            result.success(sign(pin, code))
        } catch (_: Exception) {
            result.error("pairing_identity_unavailable", null, null)
        }
    }

    @Synchronized
    private fun sign(pin: String, code: String): Map<String, String> {
        val alias = "clovertap_pair_v2_$pin"
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        if (!store.containsAlias(alias)) {
            KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore")
                .apply {
                    initialize(
                        KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_SIGN)
                            .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                            .setDigests(KeyProperties.DIGEST_SHA256)
                            .build()
                    )
                }
                .generateKeyPair()
        }
        val entry = store.getEntry(alias, null) as KeyStore.PrivateKeyEntry
        val message = JSONArray(listOf("clovertap-pair-v2", pin, code)).toString()
        val signature = Signature.getInstance("SHA256withECDSA").run {
            initSign(entry.privateKey)
            update(message.toByteArray(Charsets.UTF_8))
            sign()
        }
        val flags = Base64.URL_SAFE or Base64.NO_PADDING or Base64.NO_WRAP
        return buildMap {
            put("pairPublicKey", Base64.encodeToString(entry.certificate.publicKey.encoded, flags))
            put("pairSignature", Base64.encodeToString(signature, flags))
            Build.MODEL.trim().takeUnless { it.isEmpty() || it == Build.UNKNOWN }
                ?.let { put("deviceName", it) }
        }
    }
}
