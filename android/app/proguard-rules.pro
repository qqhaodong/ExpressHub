# WebView only evaluates an isolated, read-only page script. No JS-to-native bridge is exposed.
-keep class com.expresshub.app.worker.RefreshWorker { public <init>(...); }
