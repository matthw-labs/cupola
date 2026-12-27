package com.matthwlabs.cupola

import android.app.UiModeManager
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.provider.OpenableColumns
import android.provider.Settings
import android.view.View
import android.view.ViewTreeObserver
import android.view.WindowManager
import androidx.work.WorkManager
import com.matthwlabs.cupola.outside.OutsideLink
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.IOException
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    /** Whether Flutter has drawn its first frame: see [holdLaunchScreen]. */
    private var flutterDrawn = false

    override fun onCreate(savedInstanceState: Bundle?) {
        // First: Flutter takes its initial route from this intent.
        holdOpenedLink(restored = savedInstanceState != null)
        super.onCreate(savedInstanceState)
        holdLaunchScreen()
    }

    /**
     * Keeps a magnet link or a file that started the app out of Flutter's
     * initial route, and holds it for when Dart is listening.
     *
     * Neither names a page, so as the initial route the router would open on
     * an error. As a pushed route it takes the way it takes with Cupola already
     * open, and opens the add form over the first page (`OpenedItemsNotifier`).
     *
     * Android hands the same intent over again when it brings the activity
     * back, from its saved state or from the recents. The link was answered the
     * first time, so it is dropped then.
     */
    private fun holdOpenedLink(restored: Boolean) {
        val link = intent.data ?: return
        if (link.scheme?.lowercase() !in OPENED_SCHEMES) return
        val fromRecents =
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (!restored && !fromRecents && intent.action == Intent.ACTION_VIEW) {
            earlyLink = link.toString()
        }
        intent = Intent(intent).setData(null)
    }

    /**
     * Keeps the launch screen, Cupola's mark on the room's ground, up until
     * Flutter has drawn something to replace it.
     *
     * Without this the mark is gone in a fraction of a second. The window
     * draws its own background (`NormalTheme`, the bare ground) as soon as the
     * activity exists, Android takes that first draw as the app being ready
     * and drops the launch screen, and the ground stays empty until Flutter's
     * first frame, which a debug build takes seconds to reach. Holding the
     * window's first draw is Android's documented way to keep a launch screen
     * longer, and it works the same before Android 12, where the launch screen
     * is the starting window drawn from `LaunchTheme`.
     *
     * The ground behind Flutter stays bare on purpose: a mark there would show
     * through whenever the surface is recreated. And the hold lets go after
     * [LAUNCH_HOLD_LIMIT_MS] whatever happens, so a first frame that never
     * comes cannot leave the launch screen up for good.
     */
    private fun holdLaunchScreen() {
        val content = findViewById<View>(android.R.id.content) ?: return
        val hold = object : ViewTreeObserver.OnPreDrawListener {
            override fun onPreDraw(): Boolean {
                if (!flutterDrawn) return false
                content.viewTreeObserver.removeOnPreDrawListener(this)
                return true
            }
        }
        content.viewTreeObserver.addOnPreDrawListener(hold)
        Handler(Looper.getMainLooper()).postDelayed({
            flutterDrawn = true
            content.invalidate()
        }, LAUNCH_HOLD_LIMIT_MS)
    }

    override fun onFlutterUiDisplayed() {
        super.onFlutterUiDisplayed()
        flutterDrawn = true
        uiDisplayed = true
        findViewById<View>(android.R.id.content)?.invalidate()
        // The link that started the app, or that came while it was starting
        // (below).
        earlyLink?.let { flutterEngine?.navigationChannel?.pushRouteInformation(it) }
        earlyLink = null
    }

    /**
     * A link that arrived through [onNewIntent] before Flutter had drawn,
     * to be handed to the router once it is there.
     *
     * Tapping a widget while the app's process is gone but its task is still
     * in the recents makes Android start the activity again from its saved
     * state, with the link as a new intent on top of the original one. The
     * engine is then still starting: the router does not listen yet, and the
     * route Flutter is told of (`FlutterActivity.onNewIntent`) reaches nothing,
     * so the app opens on the screen it was last on and the tap is lost.
     *
     * [holdOpenedLink] leaves the link that started the app here too.
     */
    private var earlyLink: String? = null
    private var uiDisplayed = false

    override fun onNewIntent(intent: Intent) {
        val tap = OutsideLink.isTap(intent.data)
        super.onNewIntent(if (tap) Intent(intent).setData(null) else intent)
        // An intent with no link (the launcher's, on a task already open) must
        // not drop the one that is waiting.
        if (!uiDisplayed) {
            intent.dataString?.let { earlyLink = it }
        } else if (tap) {
            flutterEngine?.navigationChannel?.pushRouteInformation(intent.dataString!!)
        }
    }

    /**
     * The page a widget's tap starts the app on.
     *
     * Here and in [onNewIntent] the tap is taken before Flutter reads it. Its
     * link is in no filter of the manifest, on purpose (`OutsideLink`), and
     * since Flutter 3.50 a release build drops such a link unless this app is
     * what first started the activity: opened from its icon, the app came
     * forward on the page it was on and the tap was lost. Debug and profile
     * builds do not make the check, so only a release shows it
     * (`test/e2e/testlab/android_release.py`).
     */
    override fun getInitialRoute(): String? =
        if (OutsideLink.isTap(intent.data)) {
            intent.dataString
        } else {
            super.getInitialRoute()
        }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SECURE_CLIPBOARD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "copySecret" -> {
                        val secret = call.argument<String>("secret")
                        if (secret.isNullOrEmpty()) {
                            result.success(false)
                        } else {
                            result.success(copySecret(secret))
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SECURE_SCREEN_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setSecure" -> {
                        val secure = call.argument<Boolean>("secure") ?: false
                        if (secure) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LOCAL_NETWORK_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "resolve" -> resolveLocalNetwork(
                        askAgain = call.argument<Boolean>("askAgain") ?: true,
                        result = result,
                    )
                    "check" -> result.success(localNetworkStanding())
                    "repair" -> repairLocalNetwork(result)
                    "openSettings" -> result.success(openAppSettings())
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, TASK_HYGIENE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pruneFinishedWork" -> result.success(pruneFinishedWork())
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, APPEARANCE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setTheme" -> {
                        val mode = nightModeFor(call.arguments as? String)
                        if (mode == null) {
                            result.error("unknown_theme", "Not a theme name", null)
                        } else {
                            setApplicationNightMode(mode)
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, OPENED_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "read" -> {
                        val address = call.argument<String>("uri")
                        val limit = call.argument<Int>("limit")
                        if (address == null || limit == null) {
                            result.error(UNREADABLE, "No address or no limit", null)
                        } else {
                            readOpened(Uri.parse(address), limit, result)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Reads the file behind a `content:` address the app was opened with
     * (`lib/features/opened/data/opened_items.dart`): its name and its bytes.
     *
     * Off the main thread, because the file may be one its app downloads as it
     * is read.
     */
    private fun readOpened(uri: Uri, limit: Int, result: MethodChannel.Result) {
        thread(name = "read-opened") {
            val answer = runCatching {
                if (!isFromAnotherApp(uri)) throw IOException("Not another app's file")
                // A file without a name can still be added.
                val name = runCatching { openedName(uri) }.getOrNull()
                mapOf("name" to name, "bytes" to openedBytes(uri, limit))
            }
            runOnUiThread {
                answer.fold(
                    onSuccess = { result.success(it) },
                    onFailure = {
                        // The message may hold the file's address: only the
                        // reason goes back.
                        val code = if (it is TooLarge) TOO_LARGE else UNREADABLE
                        result.error(code, null, null)
                    },
                )
            }
        }
    }

    /**
     * Whether [uri] is a file another app offers. Any app can send any address
     * here, and one of Cupola's own would be read with Cupola's own rights.
     */
    private fun isFromAnotherApp(uri: Uri): Boolean {
        if (uri.scheme != "content") return false
        // An address may name a user before its authority: `0@authority`.
        val authority = uri.authority?.substringAfterLast('@') ?: return false
        val owner = packageManager.resolveContentProvider(authority, 0)?.packageName
        return owner != packageName
    }

    /** What the app that offers [uri] calls it, or null when it does not say. */
    private fun openedName(uri: Uri): String? {
        val columns = arrayOf(OpenableColumns.DISPLAY_NAME)
        return contentResolver.query(uri, columns, null, null, null)?.use { row ->
            if (row.moveToFirst() && !row.isNull(0)) row.getString(0) else null
        }
    }

    /** The bytes of [uri]. Stops at [limit]: a size declared is not a size read. */
    private fun openedBytes(uri: Uri, limit: Int): ByteArray {
        val stream = contentResolver.openInputStream(uri) ?: throw IOException("No stream")
        return stream.use { input ->
            val bytes = ByteArrayOutputStream()
            val part = ByteArray(DEFAULT_BUFFER_SIZE)
            while (true) {
                val read = input.read(part)
                if (read < 0) break
                if (bytes.size() + read > limit) throw TooLarge()
                bytes.write(part, 0, read)
            }
            bytes.toByteArray()
        }
    }

    private class TooLarge : IOException()

    /**
     * The night mode the app asks the system for, from `system`, `light` or
     * `dark` (`AppThemeMode.name`).
     */
    private fun nightModeFor(theme: String?): Int? = when (theme) {
        "light" -> UiModeManager.MODE_NIGHT_NO
        "dark" -> UiModeManager.MODE_NIGHT_YES
        // AOSP's UiModeManagerService maps AUTO to no app override: the app
        // follows the system setting again.
        "system" -> UiModeManager.MODE_NIGHT_AUTO
        else -> null
    }

    /** Persists the night mode for this app (API 31+); older systems ignore it. */
    private fun setApplicationNightMode(mode: Int) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        getSystemService(UiModeManager::class.java)?.setApplicationNightMode(mode)
    }

    /**
     * Drops WorkManager's records of jobs that have already finished.
     *
     * A background release search is a `DataTask`, which the downloader plugin
    * always runs through WorkManager, so the whole task, headers and the arr
     * admin API key with them, is stored as the job's `inputData` in
     * WorkManager's own database. That row outlives the search: the automatic
     * pruning has a **one-day** threshold and runs only when the database next
     * happens to be opened, and the plugin never prunes. Calling this at launch
     * shortens the life of that copy from "at least a day, eventually" to
     * "until the next launch".
     *
     * Two reasons it is safe to be this blunt. It only ever touches jobs in a
    * terminal state (running work is untouched), and Cupola uses neither
     * pause/resume nor `doRescheduleKilledTasks`, so there is no finished record
     * anything here still needs. It also does the plugin a favour: with the work
     * list empty, the plugin's own check for an orphaned `taskMap` becomes true
     * on the following launch and clears the same key from preferences.
     *
     * Not routed through the downloader plugin because it does not expose this;
     * `pruneWork` is WorkManager's own API and this is the only way to reach it.
     */
    private fun pruneFinishedWork(): Boolean {
        return try {
            WorkManager.getInstance(applicationContext).pruneWork()
            true
        } catch (e: IllegalStateException) {
           // WorkManager was never initialised in this process. Nothing has
            // been enqueued, so there is nothing to prune either. Dart treats
            // false as "not done" and simply tries again next launch.
            false
        }
    }

    /**
     * Answers whether Android is letting Cupola onto the local network, asking
     * the person when nobody has.
     *
     * Local Network Protections put LAN traffic behind [ACCESS_LOCAL_NETWORK],
     * and a denial does not look like one at the socket: TCP connections simply
     * time out, so a connection test blames the address the user typed. That is
     * why Dart asks before it dials, and never about an address that is not on
     * the local network.
     *
     * [askAgain] is whether a person who already said no may be asked again:
     * true under a button they pressed, false when the app opens. Android shows
     * the dialog twice at most, so the second time is theirs to spend.
     */
    private fun resolveLocalNetwork(askAgain: Boolean, result: MethodChannel.Result) {
        val standing = localNetworkStanding()
        if (standing != DENIED) {
            result.success(standing)
            return
        }
        if (!askAgain && shouldShowRequestPermissionRationale(ACCESS_LOCAL_NETWORK)) {
            result.success(DENIED)
            return
        }
        // One dialog answers every caller. Onboarding tests each configured
        // service in parallel, and Android delivers a single result per request
        // code: a second request would strand the first caller for good.
        pendingLocalNetwork.add(result)
        if (pendingLocalNetwork.size == 1) {
            requestPermissions(arrayOf(ACCESS_LOCAL_NETWORK), LOCAL_NETWORK_REQUEST)
        }
    }

    /**
     * What Android holds now, without asking anyone: [DENIED] is also the
     * permission nobody was asked for yet.
     *
     * Read off the permission itself and never off `targetSdkVersion`. An app
     * that targets less than 37 is given the permission with `INTERNET`, but
     * only when its manifest does not declare it. Ours does, so on Android 17
     * it starts denied whatever we target, and a check on the target called
     * that "unrestricted": the app could reach nothing at home and never said
     * why.
     */
    private fun localNetworkStanding(): String = when {
        Build.VERSION.SDK_INT < LOCAL_NETWORK_ENFORCED_SDK -> UNRESTRICTED
        checkSelfPermission(ACCESS_LOCAL_NETWORK) == PackageManager.PERMISSION_GRANTED -> GRANTED
        else -> DENIED
    }

    /**
     * The way out of a denial, from a button: the dialog while Android still
     * shows it, Cupola's page in Settings after that. Answers whether the
     * person was given something to act on.
     */
    private fun repairLocalNetwork(result: MethodChannel.Result) {
        if (localNetworkStanding() != DENIED) {
            result.success(true)
        } else if (shouldShowRequestPermissionRationale(ACCESS_LOCAL_NETWORK)) {
            requestPermissions(arrayOf(ACCESS_LOCAL_NETWORK), LOCAL_NETWORK_REPAIR)
            result.success(true)
        } else {
            result.success(openAppSettings())
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != LOCAL_NETWORK_REQUEST) return
        val verdict = when {
           // Dismissed without answering. Android reports that as an empty
            // array. Claiming a denial here would name the wrong cause.
            grantResults.isEmpty() -> UNKNOWN
            grantResults[0] == PackageManager.PERMISSION_GRANTED -> JUST_GRANTED
            else -> DENIED
        }
        val waiting = pendingLocalNetwork.toList()
        pendingLocalNetwork.clear()
        waiting.forEach { it.success(verdict) }
    }

    /** Cupola's own page in Settings, where the permission toggle lives. */
    private fun openAppSettings(): Boolean {
        val intent = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", packageName, null),
        )
        return try {
            startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            false
        }
    }

    /**
     * Puts [secret] on the clipboard marked as sensitive.
     *
     * From Android 13 the system shows a preview of every copy, which for a
     * credential means rendering it in cleartext over whatever is on screen.
     * `EXTRA_IS_SENSITIVE` is what suppresses that preview, and it is only
    * reachable through [ClipDescription.setExtras]. Flutter's own clipboard
     * plumbing never sets it.
     *
     * Returns false rather than throwing when there is no clipboard service, so
     * Dart can fall back to the plain copy: an unhardened key on the clipboard
     * is still better than a copy button that does nothing.
     */
    private fun copySecret(secret: String): Boolean {
        val clipboard =
            getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return false

        val clip = ClipData.newPlainText("", secret)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            clip.description.extras =
                PersistableBundle().apply {
                    putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true)
                }
        }

        return try {
            clipboard.setPrimaryClip(clip)
            true
        } catch (e: IllegalStateException) {
            // Some OEM builds throw when the app is not the focused window.
            false
        }
    }

    /** The Dart calls waiting on the permission dialog, if one is open. */
    private val pendingLocalNetwork = mutableListOf<MethodChannel.Result>()

    private companion object {
        /** The longest the launch screen waits for Flutter's first frame. */
        const val LAUNCH_HOLD_LIMIT_MS = 8_000L

        const val SECURE_CLIPBOARD_CHANNEL = "com.matthwlabs.cupola/secure_clipboard"
        const val SECURE_SCREEN_CHANNEL = "com.matthwlabs.cupola/secure_screen"
        const val LOCAL_NETWORK_CHANNEL = "com.matthwlabs.cupola/local_network"
        const val TASK_HYGIENE_CHANNEL = "com.matthwlabs.cupola/background_task_hygiene"
        const val APPEARANCE_CHANNEL = "cupola/appearance"
        const val OPENED_CHANNEL = "cupola/opened"

        /** What the manifest opens Cupola with that is not a page of it. */
        val OPENED_SCHEMES = setOf("magnet", "content")

        /** How [readOpened] says no. Dart reads the first by name. */
        const val TOO_LARGE = "too_large"
        const val UNREADABLE = "unreadable"

        /**
         * Spelled out rather than taken from `Manifest.permission`: the constant
         * does not exist below the Android 17 SDK, and the name is stable.
         */
        const val ACCESS_LOCAL_NETWORK = "android.permission.ACCESS_LOCAL_NETWORK"

        /** Android 17. No `Build.VERSION_CODES` constant for it yet. */
        const val LOCAL_NETWORK_ENFORCED_SDK = 37

        const val LOCAL_NETWORK_REQUEST = 0x10CA

        /** Asked from a button, whose answer is read when the app resumes. */
        const val LOCAL_NETWORK_REPAIR = 0x10CB

        const val UNRESTRICTED = "unrestricted"
        const val GRANTED = "granted"
        const val JUST_GRANTED = "just_granted"
        const val DENIED = "denied"
        const val UNKNOWN = "unknown"
    }
}
