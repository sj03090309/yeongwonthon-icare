package kr.icare.icare_home

import android.animation.ValueAnimator
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import android.view.animation.DecelerateInterpolator
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var deviceBridge: DeviceBridgePlugin? = null
    private var collectionBridge: CollectionBridgePlugin? = null
    private var policyBridge: AppPolicyPlugin? = null
    private var launchCover: View? = null
    private var flutterUiDisplayed = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            splashScreen.setOnExitAnimationListener { splash ->
                if (ValueAnimator.areAnimatorsEnabled()) {
                    splash.iconView?.animate()
                        ?.translationY(-6f * resources.displayMetrics.density)
                        ?.scaleX(1.04f)
                        ?.scaleY(1.04f)
                        ?.setDuration(LAUNCH_EXIT_MILLIS)
                        ?.setInterpolator(DecelerateInterpolator())
                        ?.start()
                }
                fadeLaunchCover(splash, splash::remove)
            }
        } else if (
            savedInstanceState == null && !flutterUiDisplayed && ValueAnimator.areAnimatorsEnabled()
        ) {
            val content = findViewById<ViewGroup>(android.R.id.content)
            val cover = View(this).apply {
                setBackgroundResource(R.drawable.icare_launch_cover)
                importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
            }
            content.addView(
                cover,
                ViewGroup.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT,
                ),
            )
            launchCover = cover
        }
    }

    override fun onFlutterUiDisplayed() {
        super.onFlutterUiDisplayed()
        flutterUiDisplayed = true
        launchCover?.let { cover ->
            launchCover = null
            fadeLaunchCover(cover) {
                (cover.parent as? ViewGroup)?.removeView(cover)
            }
        }
    }

    private fun fadeLaunchCover(view: View, remove: () -> Unit) {
        if (!ValueAnimator.areAnimatorsEnabled()) {
            remove()
            return
        }
        view.animate()
            .alpha(0f)
            .setDuration(LAUNCH_EXIT_MILLIS)
            .setInterpolator(DecelerateInterpolator())
            .withEndAction { remove() }
            .start()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        deviceBridge = DeviceBridgePlugin(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        collectionBridge = CollectionBridgePlugin(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        policyBridge = AppPolicyPlugin(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        deviceBridge?.close()
        deviceBridge = null
        collectionBridge?.close()
        collectionBridge = null
        policyBridge?.close()
        policyBridge = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private companion object {
        const val LAUNCH_EXIT_MILLIS = 240L
    }
}
