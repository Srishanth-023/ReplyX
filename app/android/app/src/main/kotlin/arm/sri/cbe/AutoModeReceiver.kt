package arm.sri.cbe

import android.bluetooth.BluetoothDevice
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.UserManager

/** Calendar tick and car-Bluetooth connect/disconnect events, offloaded via [goAsync]. */
class AutoModeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action != AutoModes.ACTION_TICK &&
            action != BluetoothDevice.ACTION_ACL_CONNECTED &&
            action != BluetoothDevice.ACTION_ACL_DISCONNECTED
        ) {
            return
        }

        val um = context.getSystemService(UserManager::class.java)
        if (um != null && !um.isUserUnlocked) return

        val appContext = context.applicationContext
        val deviceAddress = if (action != AutoModes.ACTION_TICK) {
            val device = if (android.os.Build.VERSION.SDK_INT >= 33) {
                intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
            }
            device?.address
        } else {
            null
        }

        val pending = goAsync()
        AppExecutors.io.execute {
            try {
                when (action) {
                    AutoModes.ACTION_TICK -> AutoModes.sync(appContext)
                    BluetoothDevice.ACTION_ACL_CONNECTED, BluetoothDevice.ACTION_ACL_DISCONNECTED -> {
                        val want = Settings.str(appContext, Settings.DRIVING_BT_ADDRESS, "")
                        if (want.isNotEmpty() && deviceAddress.equals(want, ignoreCase = true)) {
                            AutoModes.setDrivingConnected(
                                appContext,
                                action == BluetoothDevice.ACTION_ACL_CONNECTED,
                            )
                        }
                    }
                }
            } catch (e: Exception) {
                AppLog.w("AutoModeReceiver", "auto mode update failed: ${e.javaClass.simpleName}")
            } finally {
                pending.finish()
            }
        }
    }
}
