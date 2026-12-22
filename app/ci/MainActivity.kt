// Copié par preparer_android.py dans le projet Android généré.
// Ce que Flutter ne sait pas faire seul : envoyer un SMS, ouvrir l'appli
// SMS ou le téléphone, sonner l'alarme. Côté Dart : lib/natif.dart.
package fr.cyril.suivi_direct

import android.Manifest
import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.telephony.SmsManager
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

private const val DEMANDE_SMS = 4217

class MainActivity : FlutterActivity() {
    private var lecteur: MediaPlayer? = null
    private var demandeEnCours: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "suivi_direct/natif")
            .setMethodCallHandler { appel, resultat ->
                val numero = appel.argument<String>("numero") ?: ""
                val texte = appel.argument<String>("texte") ?: ""
                when (appel.method) {
                    "aPermissionSms" -> resultat.success(aPermissionSms())
                    "demanderPermissionSms" -> demanderPermissionSms(resultat)
                    "envoyerSms" -> envoyerSms(numero, texte, resultat)
                    "ouvrirSms" -> lancer(
                        Intent(Intent.ACTION_SENDTO, Uri.fromParts("smsto", numero, null))
                            .putExtra("sms_body", texte),
                        resultat,
                    )
                    "appeler" -> lancer(Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", numero, null)), resultat)
                    "ouvrirLien" -> lancer(
                        Intent(Intent.ACTION_VIEW, Uri.parse(appel.argument<String>("url") ?: "")),
                        resultat,
                    )
                    "sonner" -> { sonner(); resultat.success(null) }
                    "silence" -> { silence(); resultat.success(null) }
                    "finAlerte" -> { montrerSurVerrou(false); resultat.success(null) }
                    else -> resultat.notImplemented()
                }
            }
    }

    private fun lancer(intention: Intent, resultat: MethodChannel.Result) {
        try {
            startActivity(intention)
            resultat.success(null)
        } catch (e: Exception) {
            resultat.error("impossible", e.message, null)
        }
    }

    // ---- SMS ------------------------------------------------------------------

    private fun aPermissionSms() =
        ContextCompat.checkSelfPermission(this, Manifest.permission.SEND_SMS) == PackageManager.PERMISSION_GRANTED

    private fun demanderPermissionSms(resultat: MethodChannel.Result) {
        if (aPermissionSms()) return resultat.success(true)
        demandeEnCours?.success(false)
        demandeEnCours = resultat
        requestPermissions(arrayOf(Manifest.permission.SEND_SMS), DEMANDE_SMS)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != DEMANDE_SMS) return
        demandeEnCours?.success(aPermissionSms())
        demandeEnCours = null
    }

    /** Ne répond « réussi » que lorsque le réseau a pris le SMS en charge. */
    private fun envoyerSms(numero: String, texte: String, resultat: MethodChannel.Result) {
        if (!aPermissionSms()) return resultat.error("permission", "autorisation SMS refusée", null)
        val principal = Handler(Looper.getMainLooper())
        var recepteur: BroadcastReceiver? = null
        var termine = false
        fun finir(erreur: String?) {
            if (termine) return
            termine = true
            recepteur?.let { unregisterReceiver(it) }
            if (erreur == null) resultat.success(null) else resultat.error("echec", erreur, null)
        }
        try {
            val sms = if (Build.VERSION.SDK_INT >= 31) {
                getSystemService(SmsManager::class.java)
            } else {
                @Suppress("DEPRECATION")
                SmsManager.getDefault()
            }
            val parties = sms.divideMessage(texte)
            val action = "fr.cyril.suivi_direct.SMS_${System.nanoTime()}"
            var restantes = parties.size
            val nouveau = object : BroadcastReceiver() {
                override fun onReceive(context: Context, intent: Intent) {
                    if (resultCode != Activity.RESULT_OK) {
                        finir("refusé par le réseau (code $resultCode)")
                    } else if (--restantes == 0) {
                        finir(null)
                    }
                }
            }
            ContextCompat.registerReceiver(this, nouveau, IntentFilter(action), ContextCompat.RECEIVER_NOT_EXPORTED)
            recepteur = nouveau
            val envois = ArrayList<PendingIntent>()
            for (i in parties.indices) {
                envois.add(
                    PendingIntent.getBroadcast(
                        this, i, Intent(action).setPackage(packageName), PendingIntent.FLAG_IMMUTABLE,
                    )
                )
            }
            principal.postDelayed({ finir("pas de confirmation du réseau") }, 60_000)
            sms.sendMultipartTextMessage(numero, null, parties, envois, null)
        } catch (e: Exception) {
            finir(e.message ?: e.toString())
        }
    }

    // ---- Alarme ---------------------------------------------------------------

    private fun vibreur(): Vibrator {
        @Suppress("DEPRECATION")
        return getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
    }

    private fun sonner() {
        silence()
        // Volume « alarme » : audible même téléphone en silencieux
        val attributs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        try {
            val son = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            lecteur = MediaPlayer().apply {
                setAudioAttributes(attributs)
                setDataSource(this@MainActivity, son)
                isLooping = true
                prepare()
                start()
            }
        } catch (e: Exception) {
            // Pas de sonnerie disponible : le vibreur reste
        }
        val rythme = longArrayOf(0, 700, 400)
        if (Build.VERSION.SDK_INT >= 26) {
            @Suppress("DEPRECATION")
            vibreur().vibrate(VibrationEffect.createWaveform(rythme, 0), attributs)
        } else {
            @Suppress("DEPRECATION")
            vibreur().vibrate(rythme, 0)
        }
        montrerSurVerrou(true)
    }

    private fun silence() {
        lecteur?.release()
        lecteur = null
        vibreur().cancel()
    }

    /** Compte à rebours visible sans déverrouiller le téléphone. */
    private fun montrerSurVerrou(oui: Boolean) {
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(oui)
            setTurnScreenOn(oui)
        }
    }

    override fun onDestroy() {
        silence()
        super.onDestroy()
    }
}
