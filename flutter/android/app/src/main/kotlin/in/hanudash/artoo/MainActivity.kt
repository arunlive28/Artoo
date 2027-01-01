package `in`.hanudash.artoo

import android.os.Bundle
import android.system.Os
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        // Point Artoo's Rust SQLite transcript store to Android's sandboxed app storage
        // before flutter_rust_bridge initializes `libartoo_ffi.so`.
        try {
            Os.setenv("ARTOO_DATA_DIR", filesDir.absolutePath, true)
        } catch (_: Throwable) {
        }
        super.onCreate(savedInstanceState)
    }
}
