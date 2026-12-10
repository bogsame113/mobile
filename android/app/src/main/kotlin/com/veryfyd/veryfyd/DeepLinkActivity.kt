package com.veryfyd.veryfyd

import android.app.Activity
import android.app.ActivityManager
import android.content.ComponentName
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log

/**
 * Receives every link into the app (veryfyd:// and https://veryfyd.com) and
 * hands it to the one MainActivity, so a link never starts a second Flutter
 * engine.
 *
 * MainActivity is singleTop with taskAffinity="", so a link sent with
 * FLAG_ACTIVITY_NEW_TASK (another app's url_launcher, for one) opened a new
 * task with a second MainActivity, and two engines refreshing the same
 * rotating token end the session. singleTask would stop that, but it also
 * closes a camera, picker or permission dialog open over MainActivity whenever
 * the app icon is tapped.
 */
class DeepLinkActivity : Activity() {
    private val handler = Handler(Looper.getMainLooper())

    // Set while waiting on a live MainActivity that cannot take the link yet.
    private var waiting = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        attempt { forward(intent) }
    }

    override fun onPause() {
        super.onPause()
        // The user left before the app reopened (a start from here would now be
        // refused); the link must not open later, in the middle of something else,
        // so it is dropped, even if the user then taps the app icon.
        // A rotation only recreates this activity, which then waits again.
        if (waiting && !isChangingConfigurations) giveUp()
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    private fun giveUp() {
        waiting = false
        handler.removeCallbacksAndMessages(null)
        MainActivity.pendingLink = null
        finish()
    }

    /** Runs [step], then finishes unless [step] says it is still waiting. */
    private fun attempt(step: () -> Boolean) {
        val stillWaiting = try {
            step()
        } catch (throwable: Throwable) {
            // A link left waiting would open later, in the middle of something else.
            MainActivity.pendingLink = null
            Log.e(TAG, "Could not forward link to MainActivity", throwable)
            false
        }
        if (!stillWaiting) finish()
    }

    /** Hands the link on; true while waiting for a MainActivity to go away. */
    private fun forward(source: Intent): Boolean {
        // Only the link goes on: never the sender's flags, extras or URI grants.
        val link = Intent(this, MainActivity::class.java)
            .setAction(Intent.ACTION_VIEW)
            .setData(source.data)

        val running = MainActivity.current
        if (running != null && bringForward(running)) {
            // Its task came forward as it is, so anything open over MainActivity
            // stays open; the link arrives as a new intent, and an older link
            // still waiting must not open later.
            MainActivity.pendingLink = null
            running.deliverLink(link)
            return false
        }

        // No MainActivity that can take it now (none yet, the last one is
        // closing, or its task is gone or not one of ours); the link waits for
        // the next one created, or for this one (see waitStep).
        MainActivity.pendingLink = link

        // One is still alive but cannot take it (closing, swiped from recents,
        // or in another app's task): another now would run beside it, and moving
        // its task forward would show nothing. Wait here, still in front
        // (Android lets only a visible app start activities); waitStep decides
        // where the link goes.
        if (MainActivity.alive) {
            waiting = true
            openAfterClose(SystemClock.uptimeMillis() + CLOSE_WAIT_MS)
            return true
        }

        // A task already holds one: left from before the process was stopped, or
        // still being started (an icon tap just before the link). Bring it
        // forward rather than starting MainActivity in it: singleTop only reuses
        // a MainActivity that is already running, so that would add a second.
        val mainActivity = ComponentName(this, MainActivity::class.java)
        val earlier = appTasks().firstOrNull { baseActivity(it) == mainActivity }
        if (earlier != null) {
            earlier.moveToFront()
            return false
        }

        // Cold start. The task is opened with the app icon's own intent, so a
        // later icon tap finds it again instead of adding a second MainActivity
        // over whatever is open.
        startActivity(MainActivity.launcherIntent(this))
        return false
    }

    // A rotation recreates this activity, whose forward() starts a fresh wait.
    private fun openAfterClose(deadline: Long) {
        handler.postDelayed({ attempt { waitStep(deadline) } }, CLOSE_POLL_MS)
    }

    /** One check while waiting; true to keep waiting. */
    private fun waitStep(deadline: Long): Boolean {
        // Another link, handled meanwhile, replaced or cleared this one.
        val link = MainActivity.pendingLink ?: return stopWaiting()
        val running = MainActivity.current
        if (running != null && bringForward(running)) return deliver(running, link)
        if (!MainActivity.alive) {
            stopWaiting()
            startActivity(MainActivity.launcherIntent(this))
            return false
        }
        if (SystemClock.uptimeMillis() < deadline) {
            openAfterClose(deadline)
            return true
        }
        if (running != null) {
            // Still running, in a task that is not ours (another app started it
            // into its own): the link reaches it where it is.
            Log.w(TAG, "MainActivity's task is not listed; link delivered in place")
            return deliver(running, link)
        }
        // Starting now would run a second engine beside the old one.
        Log.w(TAG, "MainActivity did not close in time; link dropped")
        MainActivity.pendingLink = null
        return stopWaiting()
    }

    private fun deliver(running: MainActivity, link: Intent): Boolean {
        stopWaiting()
        MainActivity.pendingLink = null
        running.deliverLink(link)
        return false
    }

    private fun stopWaiting(): Boolean {
        waiting = false
        return false
    }

    /**
     * Brings [running]'s task forward without starting MainActivity, which would
     * add a second one. False when the task is gone or going (e.g. swiped from
     * recents while its MainActivity is not yet destroyed) or not one of ours;
     * waitStep then decides where the link goes.
     */
    private fun bringForward(running: MainActivity): Boolean = try {
        val task = appTasks().firstOrNull { taskId(it) == running.taskId }
        task?.moveToFront()
        task != null
    } catch (e: IllegalArgumentException) {
        Log.w(TAG, "MainActivity's task went away before the link arrived", e)
        false
    }

    private fun appTasks(): List<ActivityManager.AppTask> =
        getSystemService(ActivityManager::class.java)?.appTasks.orEmpty()

    // A task can go away between listing and reading it; that one is skipped.
    @Suppress("DEPRECATION")
    private fun taskId(task: ActivityManager.AppTask): Int? =
        runCatching { task.taskInfo.persistentId }.getOrNull()

    private fun baseActivity(task: ActivityManager.AppTask): ComponentName? =
        runCatching { task.taskInfo.baseActivity }.getOrNull()

    private companion object {
        const val TAG = "DeepLinkActivity"
        const val CLOSE_POLL_MS = 50L
        // Closing usually takes well under a second; touches stop here meanwhile.
        const val CLOSE_WAIT_MS = 3_000L
    }
}
