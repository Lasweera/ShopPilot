package com.example.shoppilot

import android.Manifest
import android.app.Activity
import android.app.PendingIntent
import android.bluetooth.BluetoothManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbEndpoint
import android.hardware.usb.UsbInterface
import android.hardware.usb.UsbManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.UUID
import kotlin.concurrent.thread

/** Receipt printers joined by Bluetooth (paired in the phone's settings) or a USB cable. */
class Printers(private val activity: Activity) {
    private val main = Handler(Looper.getMainLooper())
    private var afterPermission: (() -> Unit)? = null
    private var waitingForPermission: MethodChannel.Result? = null

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        val kind = call.argument<String>("kind")
        when (call.method) {
            "list" -> if (kind == "bluetooth") withBluetooth(result) { result.success(paired()) } else result.success(plugged())
            "print" -> {
                val id = call.argument<String>("id")!!
                val bytes = call.argument<ByteArray>("bytes")!!
                if (kind == "bluetooth") withBluetooth(result) { send(result) { bluetooth(id, bytes) } } else usb(id, bytes, result)
            }
            else -> result.notImplemented()
        }
    }

    /** Android 12 and later ask the person before an app may talk to Bluetooth devices. */
    private fun withBluetooth(result: MethodChannel.Result, action: () -> Unit) {
        if (Build.VERSION.SDK_INT < 31 || activity.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED) {
            action()
            return
        }
        waitingForPermission?.error("busy", "Try again.", null)
        waitingForPermission = result
        afterPermission = action
        activity.requestPermissions(arrayOf(Manifest.permission.BLUETOOTH_CONNECT), PERMISSION)
    }

    fun onPermission(requestCode: Int, grantResults: IntArray) {
        if (requestCode != PERMISSION) return
        val result = waitingForPermission ?: return
        val action = afterPermission
        waitingForPermission = null
        afterPermission = null
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) action?.invoke()
        else result.error("denied", "Allow Nearby devices for this app to use Bluetooth printers.", null)
    }

    private fun adapter() = (activity.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager).adapter

    @Suppress("MissingPermission")
    private fun paired(): List<Map<String, String>> =
        adapter()?.bondedDevices?.map { mapOf("id" to it.address, "name" to (it.name ?: it.address)) }.orEmpty()

    @Suppress("MissingPermission")
    private fun bluetooth(address: String, bytes: ByteArray) {
        val adapter = adapter()
        check(adapter != null && adapter.isEnabled) { "Turn Bluetooth on." }
        adapter.getRemoteDevice(address).createRfcommSocketToServiceRecord(SERIAL_PORT).use { socket ->
            socket.connect()
            socket.outputStream.write(bytes)
            socket.outputStream.flush()
            // Closing at once cuts off what the printer has not yet taken.
            Thread.sleep(600)
        }
    }

    private fun manager() = activity.getSystemService(Context.USB_SERVICE) as UsbManager

    /** The printer's way in: the interface and the endpoint data is written to. */
    private fun way(device: UsbDevice): Pair<UsbInterface, UsbEndpoint>? {
        val interfaces = (0 until device.interfaceCount).map { device.getInterface(it) }
        // Proper printers say so; many cheap ones only call themselves "vendor".
        for (wanted in listOf(UsbConstants.USB_CLASS_PRINTER, UsbConstants.USB_CLASS_VENDOR_SPEC)) {
            for (face in interfaces.filter { it.interfaceClass == wanted }) {
                val out = (0 until face.endpointCount).map { face.getEndpoint(it) }
                    .firstOrNull { it.type == UsbConstants.USB_ENDPOINT_XFER_BULK && it.direction == UsbConstants.USB_DIR_OUT }
                if (out != null) return face to out
            }
        }
        return null
    }

    private fun idOf(device: UsbDevice) = "${device.vendorId}:${device.productId}"

    private fun plugged(): List<Map<String, String>> =
        manager().deviceList.values.filter { way(it) != null }.map { mapOf("id" to idOf(it), "name" to (it.productName ?: "USB printer ${idOf(it)}")) }

    private fun usb(id: String, bytes: ByteArray, result: MethodChannel.Result) {
        val device = manager().deviceList.values.firstOrNull { idOf(it) == id }
        if (device == null) {
            result.error("missing", "The printer is not plugged in or is switched off.", null)
            return
        }
        if (manager().hasPermission(device)) {
            send(result) { write(device, bytes) }
            return
        }
        val action = "${activity.packageName}.USB_PRINTER"
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                activity.unregisterReceiver(this)
                if (manager().hasPermission(device)) send(result) { write(device, bytes) }
                else result.error("denied", "Allow access to the USB printer to print.", null)
            }
        }
        if (Build.VERSION.SDK_INT >= 33) activity.registerReceiver(receiver, IntentFilter(action), Context.RECEIVER_NOT_EXPORTED)
        else activity.registerReceiver(receiver, IntentFilter(action))
        val flags = if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
        manager().requestPermission(device, PendingIntent.getBroadcast(activity, 0, Intent(action).setPackage(activity.packageName), flags))
    }

    private fun write(device: UsbDevice, bytes: ByteArray) {
        val (face, out) = checkNotNull(way(device)) { "This USB device is not a printer." }
        val connection = checkNotNull(manager().openDevice(device)) { "Could not open the printer." }
        try {
            check(connection.claimInterface(face, true)) { "The printer is busy." }
            var sent = 0
            while (sent < bytes.size) {
                val part = bytes.copyOfRange(sent, minOf(sent + 4096, bytes.size))
                val written = connection.bulkTransfer(out, part, part.size, 5000)
                check(written > 0) { "The printer stopped taking data." }
                sent += written
            }
            connection.releaseInterface(face)
        } finally {
            connection.close()
        }
    }

    /** Printing waits on the device, so it happens off the screen's thread. */
    private fun send(result: MethodChannel.Result, work: () -> Unit) {
        thread {
            try {
                work()
                main.post { result.success(null) }
            } catch (e: IllegalStateException) {
                main.post { result.error("printer", e.message, null) }
            } catch (e: Exception) {
                main.post { result.error("printer", "Couldn't reach the printer. Check that it is on.", null) }
            }
        }
    }

    companion object {
        private const val PERMISSION = 4202
        private val SERIAL_PORT: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
    }
}
