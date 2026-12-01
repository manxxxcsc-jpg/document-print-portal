package com.documentprintportal.app

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.provider.Telephony
import android.webkit.JavascriptInterface
import org.json.JSONObject
import android.app.DownloadManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.graphics.Color
import android.view.WindowManager
import android.view.View
import android.os.Environment
import android.webkit.CookieManager
import android.webkit.DownloadListener
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Toast

class MainActivity : Activity() {
    private lateinit var webView: WebView
    private var fileCallback: ValueCallback<Array<Uri>>? = null
    private val filePickerRequest = 4102
    private val portalHost = "document-print-portal.pages.dev"
    private val epfoSmsPermissionRequest = 4207
    private var pendingEpfoCall = false
    private var epfoReceiverRegistered = false

    private val epfoBridge = object {
        @JavascriptInterface
        fun startEpfoMissedCall() {
            runOnUiThread { beginEpfoBalanceCheck() }
        }
    }

    private val epfoSmsReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
            val messages = try { Telephony.Sms.Intents.getMessagesFromIntent(intent) } catch (_: Exception) { emptyArray() }
            if (messages.isEmpty()) return
            val sender = messages.firstOrNull()?.originatingAddress.orEmpty()
            val body = messages.joinToString("\\n") { it.messageBody.orEmpty() }
            val looksLikeEpfo = sender.contains("EPFO", ignoreCase = true) || body.contains("EPFO", ignoreCase = true)
            val hasBalance = Regex("balance|employee share|employer share|passbook", RegexOption.IGNORE_CASE).containsMatchIn(body)
            if (looksLikeEpfo && hasBalance) {
                runOnUiThread {
                    val safeBody = JSONObject.quote(body)
                    webView.evaluateJavascript("window.onEpfoSmsReceived && window.onEpfoSmsReceived($safeBody)", null)
                }
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Immersive full-screen hides status bar, network/battery icons and notifications.
        window.setFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN, WindowManager.LayoutParams.FLAG_FULLSCREEN)
        @Suppress("DEPRECATION")
        window.decorView.systemUiVisibility = (
            View.SYSTEM_UI_FLAG_FULLSCREEN
                or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
                or View.SYSTEM_UI_FLAG_LAYOUT_STABLE
        )
        webView = WebView(this)
        setContentView(webView)

        CookieManager.getInstance().setAcceptCookie(true)
        CookieManager.getInstance().setAcceptThirdPartyCookies(webView, true)

        webView.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            databaseEnabled = true
            loadsImagesAutomatically = true
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            javaScriptCanOpenWindowsAutomatically = true
            setSupportMultipleWindows(false)
            allowFileAccess = false
            allowContentAccess = true
            safeBrowsingEnabled = true
        }

        webView.webViewClient = object : WebViewClient() {
            override fun onPageStarted(view: WebView?, url: String?, favicon: android.graphics.Bitmap?) {
                super.onPageStarted(view, url, favicon)
                val host = try { Uri.parse(url).host } catch (_: Exception) { null }
                if (host == portalHost) webView.addJavascriptInterface(epfoBridge, "DPPAndroid")
                else webView.removeJavascriptInterface("DPPAndroid")
            }

            override fun onPageFinished(view: WebView?, url: String?) {
                super.onPageFinished(view, url)
                view?.evaluateJavascript(DPP_LOADING_SCRIPT, null)
            }

            override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean {
                val url = request?.url ?: return false
                // Keep all normal web pages (portal, government sites, banks, payment pages)
                // inside the app's WebView. Only hand off app/deep-link schemes to Android.
                if (url.scheme == "https" || url.scheme == "http") return false
                openExternal(url)
                return true
            }
        }

        webView.webChromeClient = object : WebChromeClient() {
            override fun onShowFileChooser(
                view: WebView?,
                callback: ValueCallback<Array<Uri>>?,
                params: FileChooserParams?
            ): Boolean {
                fileCallback?.onReceiveValue(null)
                fileCallback = callback
                return try {
                    val intent = params?.createIntent() ?: Intent(Intent.ACTION_GET_CONTENT).apply {
                        type = "*/*"
                        addCategory(Intent.CATEGORY_OPENABLE)
                    }
                    startActivityForResult(intent, filePickerRequest)
                    true
                } catch (_: Exception) {
                    fileCallback?.onReceiveValue(null)
                    fileCallback = null
                    Toast.makeText(this@MainActivity, "File picker open nahi hua", Toast.LENGTH_SHORT).show()
                    false
                }
            }
        }

        webView.setDownloadListener(DownloadListener { url, userAgent, contentDisposition, mimeType, _ ->
            try {
                val request = DownloadManager.Request(Uri.parse(url))
                    .setMimeType(mimeType)
                    .addRequestHeader("User-Agent", userAgent)
                    .addRequestHeader("Cookie", CookieManager.getInstance().getCookie(url) ?: "")
                    .setTitle("Document Print Portal download")
                    .setDescription("Downloading file")
                    .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                    .setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, "DPP-" + System.currentTimeMillis())
                (getSystemService(DOWNLOAD_SERVICE) as DownloadManager).enqueue(request)
                Toast.makeText(this, "Download shuru ho gaya", Toast.LENGTH_SHORT).show()
            } catch (_: Exception) {
                Toast.makeText(this, "Download shuru nahi ho saka", Toast.LENGTH_LONG).show()
            }
        })

        if (savedInstanceState == null) {
            webView.loadUrl(BuildConfig.PORTAL_URL)
        } else {
            webView.restoreState(savedInstanceState)
        }
    }


    private val DPP_LOADING_SCRIPT = """
        (function () {
          if (window.__dppLoaderInstalled) { var old=document.getElementById('dpp-native-loader'); if(old) old.style.display='none'; return; }
          window.__dppLoaderInstalled = true;
          var style=document.createElement('style');
          style.textContent =
            '#dpp-native-loader{position:fixed;inset:0;z-index:2147483647;background:rgba(4,18,48,.78);display:none;align-items:center;justify-content:center;pointer-events:none;backdrop-filter:blur(3px)}' +
            '.dpp-loader-core{width:112px;height:112px;position:relative;display:grid;place-items:center}' +
            '.dpp-loader-ring{position:absolute;inset:0;border-radius:50%;background:conic-gradient(from 0deg,transparent 0 18%,#26e68a 32%,#a5ffd0 39%,transparent 52% 68%,#18b978 82%,transparent 94%);animation:dppSpin .85s linear infinite;filter:drop-shadow(0 0 8px #21df8b)}' +
            '.dpp-loader-ring:before{content:"";position:absolute;inset:5px;border-radius:50%;background:#071b49}' +
            '.dpp-loader-logo{position:relative;width:70px;height:70px;border-radius:20px;background:linear-gradient(145deg,#123d82,#071b49);border:1px solid #54f0a7;display:grid;place-items:center;color:#fff;font:bold 25px Arial;letter-spacing:-2px;box-shadow:0 0 22px #20df8b88}' +
            '.dpp-loader-caption{position:absolute;top:126px;color:#fff;font:600 12px Arial;letter-spacing:2px;text-shadow:0 1px 5px #000}' +
            '@keyframes dppSpin{to{transform:rotate(360deg)}}';
          document.head.appendChild(style);
          var overlay=document.createElement('div'); overlay.id='dpp-native-loader';
          overlay.innerHTML='<div class="dpp-loader-core"><div class="dpp-loader-ring"></div><div class="dpp-loader-logo">DPP</div><div class="dpp-loader-caption">PROCESSING...</div></div>';
          document.body.appendChild(overlay);
          var timer=null;
          function show(){overlay.style.display='flex';if(timer)clearTimeout(timer);timer=setTimeout(hide,20000);}
          function hide(){overlay.style.display='none';if(timer)clearTimeout(timer);timer=null;}
          window.__dppShowLoader=show; window.__dppHideLoader=hide;
          document.addEventListener('click',function(e){
            var target=e.target && e.target.closest ? e.target.closest('a,button,[role="button"],input[type="submit"],input[type="button"],.service,.featured-card') : null;
            if(!target || target.disabled || target.getAttribute('aria-disabled')==='true') return;
            // Menu toggles and in-app navigation should open/close immediately, not show the full-screen processing overlay.
            if(target.matches('.more-button,.mobile-menu-button,.more-menu button,.sidebar button[data-page]')) return;
            show();
          },true);
          document.addEventListener('submit',function(){show();},true);
          window.addEventListener('pageshow',hide);
          window.addEventListener('load',hide);
        })();
    """.trimIndent()

    private fun beginEpfoBalanceCheck() {
        if (checkSelfPermission(android.Manifest.permission.RECEIVE_SMS) != PackageManager.PERMISSION_GRANTED) {
            pendingEpfoCall = true
            requestPermissions(arrayOf(android.Manifest.permission.RECEIVE_SMS), epfoSmsPermissionRequest)
            return
        }
        registerEpfoSmsReceiver()
        openEpfoDialer()
    }

    private fun registerEpfoSmsReceiver() {
        if (epfoReceiverRegistered) return
        val filter = IntentFilter(Telephony.Sms.Intents.SMS_RECEIVED_ACTION)
        try {
            if (android.os.Build.VERSION.SDK_INT >= 33) {
                registerReceiver(epfoSmsReceiver, filter, "android.permission.BROADCAST_SMS", null, Context.RECEIVER_EXPORTED)
            } else {
                @Suppress("DEPRECATION")
                registerReceiver(epfoSmsReceiver, filter, "android.permission.BROADCAST_SMS", null)
            }
            epfoReceiverRegistered = true
        } catch (_: Exception) {
            Toast.makeText(this, "SMS receiver start nahi ho saka. Official Passbook ka use karein.", Toast.LENGTH_LONG).show()
        }
    }

    private fun openEpfoDialer() {
        try {
            startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:9966044425")))
            webView.evaluateJavascript("window.onEpfoDialerOpened && window.onEpfoDialerOpened()", null)
        } catch (_: Exception) {
            webView.evaluateJavascript("window.onEpfoSmsPermissionDenied && window.onEpfoSmsPermissionDenied()", null)
            Toast.makeText(this, "Phone dialer open nahi hua", Toast.LENGTH_LONG).show()
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == epfoSmsPermissionRequest) {
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            if (granted && pendingEpfoCall) {
                registerEpfoSmsReceiver()
                openEpfoDialer()
            } else {
                webView.evaluateJavascript("window.onEpfoSmsPermissionDenied && window.onEpfoSmsPermissionDenied()", null)
            }
            pendingEpfoCall = false
        }
    }

    private fun openExternal(uri: Uri) {
        try {
            startActivity(Intent(Intent.ACTION_VIEW, uri))
        } catch (_: ActivityNotFoundException) {
            Toast.makeText(this, "Is link ko kholne ke liye app nahi mili", Toast.LENGTH_SHORT).show()
        }
    }

    @Deprecated("Deprecated in Android but required for WebView file chooser compatibility")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == filePickerRequest) {
            val result = if (resultCode == RESULT_OK && data != null) WebChromeClient.FileChooserParams.parseResult(resultCode, data) else null
            fileCallback?.onReceiveValue(result)
            fileCallback = null
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        webView.saveState(outState)
        super.onSaveInstanceState(outState)
    }

    @Deprecated("Deprecated in Android but required for Android back navigation")
    override fun onBackPressed() {
        if (this::webView.isInitialized && webView.canGoBack()) webView.goBack() else super.onBackPressed()
    }

    override fun onDestroy() {
        if (epfoReceiverRegistered) {
            try { unregisterReceiver(epfoSmsReceiver) } catch (_: Exception) {}
            epfoReceiverRegistered = false
        }
        if (this::webView.isInitialized) {
            webView.stopLoading()
            webView.destroy()
        }
        super.onDestroy()
    }
}
