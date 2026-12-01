# Flutter
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.**  { *; }
-keep class io.flutter.util.**  { *; }
-keep class io.flutter.view.**  { *; }
-keep class io.flutter.**  { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.embedding.**

# Firebase / Firestore / Auth
-keep class com.google.firebase.** { *; }
-keep class com.google.android.gms.** { *; }
-dontwarn com.google.firebase.**
-dontwarn com.google.android.gms.**
-keepnames class com.google.protobuf.** { *; }
-dontwarn com.google.protobuf.**

# Flutter local notifications
-keep class com.dexterous.flutterlocalnotifications.** { *; }

# printing / pdf
-dontwarn com.shockwave.**
-keep class com.shockwave.** { *; }

# image_picker
-keep class io.flutter.plugins.imagepicker.** { *; }
