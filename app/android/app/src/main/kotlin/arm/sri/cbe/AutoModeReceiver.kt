package arm.sri.cbe

import android.bluetooth.BluetoothDevice
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Calendar tick and car-Bluetooth connect/disconnect events. */
class AutoModeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        try {
            when (intent.action) {
                AutoModes.ACTION_TICK -> AutoModes.sync(context)
                BluetoothDevice.ACTION_ACL_CONNECTED, BluetoothDevice.ACTION_ACL_DISCONNECTED -> {
                    val device = if (android.os.Build.VERSION.SDK_INT >= 33) {
                        intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
                    } else {
                        @Suppress("DEPRECATION")
                        intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
                    }
                    val want = Settings.str(context, Settings.DRIVING_BT_ADDRESS, "")
                    if (want.isNotEmpty() && device?.address.equals(want, ignoreCase = true)) {
                        AutoModes.setDrivingConnected(
                            context, intent.action == BluetoothDevice.ACTION_ACL_CONNECTED,
                        )
                    }
                }
            }
        } catch (e: Exception) {
            AppLog.w("AutoModeReceiver", "auto mode update failed: ${e.javaClass.simpleName}")
        }
    }
}
