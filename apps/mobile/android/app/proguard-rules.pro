# R8 / ProGuard Anti-Reverse-Engineering rules for DNK Radio v8.1.0+83 release builds.
# Referenced from app/build.gradle.kts (release buildType, isMinifyEnabled = true).

# ---- Anti-RE obfuscation & log stripping ----
-repackageclasses 'o'
-allowaccessmodification
-renamesourcefileattribute SourceFile
-assumenosideeffects class android.util.Log {
    public static boolean isLoggable(java.lang.String, int);
    public static int v(...);
    public static int d(...);
    public static int i(...);
}

# ---- App entry activity referenced from AndroidManifest.xml ----
-keep class app.dnkradio.dnk_radio.MainActivity { *; }

# ---- Android WebView JavascriptInterface (Cloudflare Turnstile native bridge) ----
-keepattributes JavascriptInterface
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
-keep class app.dnkradio.dnk_radio.MainActivity$TurnstileJsInterface { *; }

# ---- Flutter engine and generated plugin registrant ----
-keep class io.flutter.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class io.flutter.embedding.** { *; }
-dontwarn io.flutter.embedding.**

# Flutter deferred components / Play Core (optional at runtime)
-dontwarn com.google.android.play.core.**
-keep class com.google.android.play.core.** { *; }

# ---- WebRTC (flutter_webrtc) ----
# Native methods are resolved by name via JNI, so keep everything.
-keep class org.webrtc.** { *; }
-keepclassmembers class org.webrtc.** { *; }
-dontwarn org.webrtc.**
-keep class com.cloudwebrtc.** { *; }
-dontwarn com.cloudwebrtc.**

# ---- Audio, Background ForegroundService, Permissions, Media & Storage plugins ----
-keep class xyz.luan.audioplayers.** { *; }
-dontwarn xyz.luan.audioplayers.**
-keep class com.ryanheise.audioservice.** { *; }
-keep class com.ryanheise.audio_session.** { *; }
-dontwarn com.ryanheise.**
-keep class com.baseflow.permissionhandler.** { *; }
-dontwarn com.baseflow.permissionhandler.**
-keep class com.miguelruivo.flutter.picker.** { *; }
-dontwarn com.miguelruivo.flutter.picker.**
-keep class dev.fluttercommunity.plus.wakelock.** { *; }
-dontwarn dev.fluttercommunity.plus.wakelock.**
-keep class com.tekartik.sqflite.** { *; }
-dontwarn com.tekartik.sqflite.**

# ---- Google Sign-In / Credential Manager ----
-keep class com.google.android.gms.auth.** { *; }
-keep class com.google.android.libraries.identity.googleid.** { *; }
-dontwarn com.google.android.gms.**
-dontwarn com.google.android.libraries.identity.**

# ---- Kotlin ----
-keepclassmembers class **$WhenMappings { <fields>; }
-keep class kotlin.Metadata { *; }
-dontwarn kotlin.**

# ---- Keep annotations and generic signatures (JSON/Coroutine/Plugin models) ----
-keepattributes *Annotation*, Signature, InnerClasses, EnclosingMethod
-keepattributes RuntimeVisibleAnnotations, RuntimeVisibleParameterAnnotations

# ---- AndroidX / core desugaring ----
-dontwarn sun.misc.**
-keep class androidx.** { *; }
-dontwarn androidx.**

# ---- Crash-safe line numbers (source filenames scrubbed above) ----
-keepattributes SourceFile, LineNumberTable
