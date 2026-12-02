# R8 / ProGuard rules for DNK Radio release builds.
# Referenced from app/build.gradle.kts (release buildType, isMinifyEnabled = true).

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

# ---- Audio / socket / reflection used by plugins ----
-keep class com.cloudwebrtc.webrtc.** { *; }
-dontwarn com.cloudwebrtc.webrtc.**

# ---- Kotlin ----
-keepclassmembers class **$WhenMappings { <fields>; }
-keep class kotlin.Metadata { *; }
-dontwarn kotlin.**

# ---- Keep annotations and generic signatures (Gson/Moshi/JSON models) ----
-keepattributes *Annotation*, Signature, InnerClasses, EnclosingMethod
-keepattributes RuntimeVisibleAnnotations, RuntimeVisibleParameterAnnotations

# ---- AndroidX / core desugaring ----
-dontwarn sun.misc.**
-keep class androidx.** { *; }
-dontwarn androidx.**

# ---- Crash-safe line numbers ----
-keepattributes SourceFile, LineNumberTable
-renamesourcefileattribute SourceFile
