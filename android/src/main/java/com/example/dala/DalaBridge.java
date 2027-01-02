package com.example.dala;

import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothDevice;
import android.bluetooth.BluetoothGatt;
import android.bluetooth.BluetoothGattCallback;
import android.bluetooth.BluetoothGattDescriptor;
import android.bluetooth.BluetoothGattCharacteristic;
import android.bluetooth.BluetoothGattService;
import android.bluetooth.BluetoothManager;
import android.bluetooth.BluetoothProfile;
import android.bluetooth.le.BluetoothLeScanner;
import android.bluetooth.le.ScanCallback;
import android.bluetooth.le.ScanFilter;
import android.bluetooth.le.ScanResult;
import android.bluetooth.le.ScanSettings;
import android.content.Context;
import android.content.pm.PackageManager;
import android.net.wifi.WifiInfo;
import android.net.wifi.WifiManager;
import android.content.BroadcastReceiver;
import android.content.Intent;
import android.content.IntentFilter;
import android.os.Build;
import android.app.Activity;
import android.app.PendingIntent;
import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;
import android.nfc.NdefMessage;
import android.nfc.NdefRecord;
import android.nfc.NfcAdapter;
import android.nfc.Tag;
import android.nfc.tech.Ndef;
import android.os.Handler;
import android.os.Looper;
import android.os.ParcelUuid;
import android.os.PowerManager;
import android.util.Log;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

/**
 * DalaBridge - Java bridge class for Dala framework Android integration.
 * Handles Bluetooth Low Energy (BLE) operations and other native functionality.
 */
public class DalaBridge {
    private static final String TAG = "DalaBridge";

    private static Context appContext;
    private static Context context;
    private static BluetoothManager bluetoothManager;

    private static Context getContext() {
        return context != null ? context : appContext;
    }
    private static BluetoothAdapter bluetoothAdapter;
    private static BluetoothLeScanner bleScanner;
    private static Handler mainHandler;

    // Store GATT connections by device ID (MAC address)
    private static Map<String, BluetoothGatt> gattConnections = new HashMap<>();

    // Scan callback
    private static ScanCallback scanCallback;
    private static boolean isScanning = false;
    private static final DalaBleState.ScanState bleScanState = new DalaBleState.ScanState();

    // Motion sensors
    private static SensorManager sensorManager;
    private static Sensor accelerometer;
    private static Sensor gyroscope;
    private static boolean motionRunning = false;
    private static Handler motionHandler;
    private static final Object motionLock = new Object();
    private static float lastAx, lastAy, lastAz;
    private static float lastGx, lastGy, lastGz;
    private static long lastMotionTimestamp;
    private static int motionIntervalMs = 100;
    private static boolean wantAccel = false;
    private static boolean wantGyro = false;

    // NFC
    private static NfcAdapter nfcAdapter;
    private static boolean nfcScanning = false;

    // Native function declarations (implemented in Rust NIF)
    private static native void nativeBluetoothDeviceFound(String deviceId, String name, int rssi);
    private static native void nativeBluetoothStateChanged(String state);
    private static native void nativeBluetoothConnected(String deviceId);
    private static native void nativeBluetoothConnectFailed(String deviceId, String error);
    private static native void nativeBluetoothDisconnected(String deviceId);
    private static native void nativeBluetoothServicesDiscovered(String deviceId, String servicesJson);
    private static native void nativeBluetoothCharacteristicRead(String deviceId, String service, String characteristic, byte[] value);
    private static native void nativeBluetoothCharacteristicWritten(String deviceId, String service, String characteristic);
    private static native void nativeBluetoothNotificationReceived(String deviceId, String service, String characteristic, byte[] value);
    private static native void nativeBluetoothOperationError(String deviceId, String operation, String error);

    // WiFi native methods
    private static native void nativeWifiStateChanged(String infoJson);
    private static native void nativeWifiScanResult(String resultsJson);
    private static native void nativeWifiScanError(String error);

    // Motion sensor native methods
    private static native void nativeMotionData(float ax, float ay, float az, float gx, float gy, float gz, long timestamp);

    // NFC native methods
    private static native void nativeNFCTagDiscovered(String tech, String payload);
    private static native void nativeNFCError(String error);

    /**
     * Initialize the bridge with application context.
     * Call this from your main activity or application class.
     */
    public static void init(Context context) {
        appContext = context.getApplicationContext();
        DalaBridge.context = context;
        bluetoothManager = (BluetoothManager) appContext.getSystemService(Context.BLUETOOTH_SERVICE);
        if (bluetoothManager != null) {
            bluetoothAdapter = bluetoothManager.getAdapter();
        }
        mainHandler = new Handler(Looper.getMainLooper());
        registerBluetoothStateReceiver();

        // Initialize sensor manager
        sensorManager = (SensorManager) appContext.getSystemService(Context.SENSOR_SERVICE);

        Log.i(TAG, "DalaBridge initialized");
    }

    // ========================================================================
    // UI Rendering
    // ========================================================================

    /**
     * Set the root UI tree from binary data.
     * Called from the Rust NIF via JNI to push rendered UI trees to the native side.
     *
     * @param data       Binary-encoded UI tree (Dala binary protocol v3)
     * @param transition Navigation transition type (e.g. "none", "push", "pop")
     */
    public interface UiListener {
        void onTreeUpdated(DalaBinaryProtocol.Node tree, String transition);
    }

    private static volatile UiListener uiListener;
    private static volatile DalaUiPipeline uiPipeline;

    public static void setUiListener(UiListener listener) {
        uiListener = listener;
    }

    private static DalaUiPipeline ensureUiPipeline() {
        DalaUiPipeline pipeline = uiPipeline;
        if (pipeline == null) {
            synchronized (DalaBridge.class) {
                pipeline = uiPipeline;
                if (pipeline == null) {
                    Handler handler = mainHandler;
                    if (handler == null) {
                        handler = new Handler(Looper.getMainLooper());
                        mainHandler = handler;
                    }
                    final Handler dispatchHandler = handler;
                    pipeline = new DalaUiPipeline(
                            task -> dispatchHandler.post(task),
                            (tree, transition) -> {
                                UiListener listener = uiListener;
                                if (listener != null) listener.onTreeUpdated(tree, transition);
                            });
                    uiPipeline = pipeline;
                }
            }
        }
        return pipeline;
    }

    public static boolean setRootFromBinary(byte[] data, String transition) {
        boolean accepted = ensureUiPipeline().setRootFromBinary(data, transition);
        if (accepted) {
            Log.i(TAG, "setRootFromBinary: accepted v5 tree transition=" + transition);
        } else {
            Log.e(TAG, "setRootFromBinary: rejected malformed or stale tree");
        }
        return accepted;
    }

    public static boolean applyPatches(byte[] data) {
        boolean accepted = ensureUiPipeline().applyPatches(data);
        if (accepted) {
            Log.i(TAG, "applyPatches: accepted v5 patch frame (" + data.length + " bytes)");
        } else {
            Log.w(TAG, "applyPatches: rejected malformed or stale patch frame");
        }
        return accepted;
    }

    public static DalaBinaryProtocol.Node getRetainedTree() {
        return ensureUiPipeline().retainedTree();
    }

    // Typed UI event senders (implemented in native/dala_nif/ffi.rs + android.rs JNI).
    private static native void nativeUiEventVoid(long regId, int kind);
    private static native void nativeUiEventString(long regId, int kind, String value);
    private static native void nativeUiEventBool(long regId, int kind, boolean value);
    private static native void nativeUiEventDouble(long regId, int kind, double value);
    private static native void nativeUiEventJson(long regId, int kind, String json);
    private static native void nativeUiComponentEvent(long handle, String event, String payloadJson);

    public static void uiEventVoid(long regId, int kind) {
        nativeUiEventVoid(regId, kind);
    }

    public static void uiEventString(long regId, int kind, String value) {
        nativeUiEventString(regId, kind, value == null ? "" : value);
    }

    public static void uiEventBool(long regId, int kind, boolean value) {
        nativeUiEventBool(regId, kind, value);
    }

    public static void uiEventDouble(long regId, int kind, double value) {
        nativeUiEventDouble(regId, kind, value);
    }

    public static void uiEventJson(long regId, int kind, String json) {
        nativeUiEventJson(regId, kind, json == null ? "{}" : json);
    }

    public static void uiComponentEvent(long handle, String event, String payloadJson) {
        nativeUiComponentEvent(handle, event, payloadJson == null ? "{}" : payloadJson);
    }

    private static void registerBluetoothStateReceiver() {
        if (appContext == null) return;
        if (bluetoothStateReceiver != null) {
            try { appContext.unregisterReceiver(bluetoothStateReceiver); } catch (Exception ignored) {}
        }
        bluetoothStateReceiver = new BroadcastReceiver() {
            @Override
            public void onReceive(Context context, Intent intent) {
                if (!BluetoothAdapter.ACTION_STATE_CHANGED.equals(intent.getAction())) return;
                int state = intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, BluetoothAdapter.ERROR);
                nativeBluetoothStateChanged(DalaBleState.normalizeAdapterState(state));
            }
        };
        try {
            appContext.registerReceiver(bluetoothStateReceiver, new IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED));
        } catch (Exception e) {
            Log.e(TAG, "Failed to register bluetooth state receiver", e);
        }
    }

    // ========================================================================
    // Bluetooth State
    // ========================================================================

    public static String bluetoothGetState() {
        if (bluetoothAdapter == null) {
            return "unsupported";
        }
        return DalaBleState.normalizeAdapterState(bluetoothAdapter.getState());
    }

    // ========================================================================
    // BLE Scanning
    // ========================================================================

    public static void bluetoothStartScan(List<String> serviceUuids, long timeoutMs) {
        if (bluetoothAdapter == null || !bluetoothAdapter.isEnabled()) {
            Log.e(TAG, "Bluetooth not available or not enabled");
            return;
        }

        bleScanner = bluetoothAdapter.getBluetoothLeScanner();
        if (bleScanner == null) {
            Log.e(TAG, "BluetoothLeScanner not available");
            return;
        }

        // Build scan filters from service UUIDs
        List<ScanFilter> filters = new ArrayList<>();
        if (serviceUuids != null && !serviceUuids.isEmpty()) {
            for (String uuid : serviceUuids) {
                try {
                    ScanFilter filter = new ScanFilter.Builder()
                            .setServiceUuid(new ParcelUuid(UUID.fromString(uuid)))
                            .build();
                    filters.add(filter);
                } catch (IllegalArgumentException e) {
                    Log.e(TAG, "Invalid UUID: " + uuid, e);
                }
            }
        }

        // Scan settings
        ScanSettings settings = new ScanSettings.Builder()
                .setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY)
                .build();

        // Create scan callback
        scanCallback = new ScanCallback() {
            @Override
            public void onScanResult(int callbackType, ScanResult result) {
                BluetoothDevice device = result.getDevice();
                String deviceId = device.getAddress();
                String name = device.getName();
                int rssi = result.getRssi();

                Log.d(TAG, "Device found: " + deviceId + " (" + name + "), RSSI: " + rssi);
                nativeBluetoothDeviceFound(deviceId, name != null ? name : "", rssi);
            }

            @Override
            public void onScanFailed(int errorCode) {
                Log.e(TAG, "Scan failed with error code: " + errorCode);
                isScanning = false;
            }
        };

        // Start scan
        try {
            if (isScanning) {
                bluetoothStopScan();
            }
            final long generation = DalaBleState.startScan(bleScanState);
            bleScanner.startScan(filters, settings, scanCallback);
            isScanning = true;
            Log.i(TAG, "BLE scan started");

            // Stop scan after timeout (generation-guarded).
            if (timeoutMs > 0) {
                mainHandler.postDelayed(() -> {
                    if (DalaBleState.shouldStopForTimeout(bleScanState, generation)) {
                        bluetoothStopScan();
                    }
                }, timeoutMs);
            }
        } catch (SecurityException e) {
            DalaBleState.stopScan(bleScanState);
            isScanning = false;
            Log.e(TAG, "Permission denied for BLE scan", e);
        }
    }

    public static void bluetoothStopScan() {
        if (!DalaBleState.stopScan(bleScanState)) {
            isScanning = false;
            return;
        }
        if (bleScanner == null || scanCallback == null) {
            isScanning = false;
            return;
        }

        try {
            bleScanner.stopScan(scanCallback);
            isScanning = false;
            Log.i(TAG, "BLE scan stopped");
        } catch (SecurityException e) {
            isScanning = false;
            Log.e(TAG, "Permission denied for stopping BLE scan", e);
        }
    }

    // ========================================================================
    // GATT Connection
    // ========================================================================

    public static void bluetoothConnect(String deviceId) {
        if (bluetoothAdapter == null) {
            nativeBluetoothConnectFailed(String.valueOf(deviceId), "bluetooth_unavailable");
            Log.e(TAG, "Bluetooth not available");
            return;
        }
        if (!DalaBleState.isValidDeviceId(deviceId)) {
            nativeBluetoothConnectFailed(String.valueOf(deviceId), "invalid_device_id");
            Log.e(TAG, "Invalid device id: " + deviceId);
            return;
        }

        BluetoothDevice device;
        try {
            device = bluetoothAdapter.getRemoteDevice(deviceId);
        } catch (IllegalArgumentException e) {
            nativeBluetoothConnectFailed(String.valueOf(deviceId), "invalid_device_id");
            Log.e(TAG, "Device not found: " + deviceId, e);
            return;
        }
        if (device == null) {
            nativeBluetoothConnectFailed(String.valueOf(deviceId), "device_not_found");
            Log.e(TAG, "Device not found: " + deviceId);
            return;
        }

        // Create GATT callback
        BluetoothGattCallback gattCallback = new BluetoothGattCallback() {
            @Override
            public void onConnectionStateChange(BluetoothGatt gatt, int status, int newState) {
                String devId = gatt.getDevice().getAddress();
                if (status != BluetoothGatt.GATT_SUCCESS && newState != BluetoothProfile.STATE_DISCONNECTED) {
                    Log.e(TAG, "GATT connection state error for " + devId + ", status: " + status);
                    nativeBluetoothConnectFailed(devId, DalaBleState.gattStatusError(status, "connect"));
                    try { gatt.close(); } catch (Exception ignored) {}
                    return;
                }
                if (newState == BluetoothProfile.STATE_CONNECTED) {
                    Log.i(TAG, "Connected to " + devId);
                    gattConnections.put(devId, gatt);
                    nativeBluetoothConnected(devId);
                    gatt.discoverServices();
                } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                    Log.i(TAG, "Disconnected from " + devId);
                    BluetoothGatt removed = gattConnections.remove(devId);
                    DalaBleState.clearNotifications(bleNotificationState, devId);
                    if (status != BluetoothGatt.GATT_SUCCESS && removed == null) {
                        nativeBluetoothConnectFailed(devId, DalaBleState.gattStatusError(status, "connect"));
                    } else {
                        nativeBluetoothDisconnected(devId);
                    }
                    try { gatt.close(); } catch (Exception ignored) {}
                }
            }

            @Override
            public void onServicesDiscovered(BluetoothGatt gatt, int status) {
                String devId = gatt.getDevice().getAddress();
                if (status == BluetoothGatt.GATT_SUCCESS) {
                    Log.i(TAG, "Services discovered for " + devId);
                    StringBuilder json = new StringBuilder("[");
                    List<BluetoothGattService> services = gatt.getServices();
                    for (int i = 0; i < services.size(); i++) {
                        BluetoothGattService service = services.get(i);
                        if (i > 0) json.append(",");
                        json.append("\"").append(service.getUuid().toString()).append("\"");
                    }
                    json.append("]");
                    nativeBluetoothServicesDiscovered(devId, json.toString());
                } else {
                    Log.e(TAG, "Service discovery failed for " + devId + ", status: " + status);
                    nativeBluetoothOperationError(devId, "discover_services", DalaBleState.gattStatusError(status, "discover_services"));
                }
            }

            @Override
            public void onCharacteristicRead(BluetoothGatt gatt,
                                             BluetoothGattCharacteristic characteristic,
                                             int status) {
                String devId = gatt.getDevice().getAddress();
                UUID serviceUuid = characteristic.getService().getUuid();
                UUID charUuid = characteristic.getUuid();
                byte[] value = characteristic.getValue();

                if (status == BluetoothGatt.GATT_SUCCESS) {
                    Log.d(TAG, "Characteristic read: " + charUuid);
                    nativeBluetoothCharacteristicRead(devId, serviceUuid.toString(),
                                                     charUuid.toString(), value);
                } else {
                    Log.e(TAG, "Characteristic read failed: " + charUuid + ", status: " + status);
                    nativeBluetoothOperationError(devId, "read_characteristic", DalaBleState.gattStatusError(status, "read"));
                }
            }

            @Override
            public void onCharacteristicWrite(BluetoothGatt gatt,
                                              BluetoothGattCharacteristic characteristic,
                                              int status) {
                String devId = gatt.getDevice().getAddress();
                UUID serviceUuid = characteristic.getService().getUuid();
                UUID charUuid = characteristic.getUuid();

                if (status == BluetoothGatt.GATT_SUCCESS) {
                    Log.d(TAG, "Characteristic written: " + charUuid);
                    nativeBluetoothCharacteristicWritten(devId, serviceUuid.toString(),
                                                        charUuid.toString());
                } else {
                    Log.e(TAG, "Characteristic write failed: " + charUuid + ", status: " + status);
                    nativeBluetoothOperationError(devId, "write_characteristic", DalaBleState.gattStatusError(status, "write"));
                }
            }

            @Override
            public void onCharacteristicChanged(BluetoothGatt gatt,
                                               BluetoothGattCharacteristic characteristic) {
                String devId = gatt.getDevice().getAddress();
                UUID serviceUuid = characteristic.getService().getUuid();
                UUID charUuid = characteristic.getUuid();
                byte[] value = characteristic.getValue();

                if (!DalaBleState.shouldEmitNotification(bleNotificationState, devId,
                        serviceUuid.toString(), charUuid.toString(), value)) {
                    Log.d(TAG, "Duplicate BLE notification suppressed: " + charUuid);
                    return;
                }
                Log.d(TAG, "Notification received: " + charUuid);
                nativeBluetoothNotificationReceived(devId, serviceUuid.toString(),
                                                   charUuid.toString(), value);
            }
        };

        // Connect to GATT server
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                device.connectGatt(appContext, false, gattCallback, BluetoothDevice.TRANSPORT_LE);
            } else {
                device.connectGatt(appContext, false, gattCallback);
            }
            Log.i(TAG, "Connecting to " + deviceId);
        } catch (SecurityException e) {
            Log.e(TAG, "Permission denied for GATT connection", e);
        }
    }

    public static void bluetoothDisconnect(String deviceId) {
        BluetoothGatt gatt = gattConnections.get(deviceId);
        if (gatt != null) {
            try {
                gatt.disconnect();
                Log.i(TAG, "Disconnecting from " + deviceId);
            } catch (SecurityException e) {
                Log.e(TAG, "Permission denied for disconnect", e);
            }
        }
    }

    // ========================================================================
    // GATT Operations
    // ========================================================================

    public static void bluetoothDiscoverServices(String deviceId) {
        BluetoothGatt gatt = gattConnections.get(deviceId);
        if (gatt != null) {
            gatt.discoverServices();
            Log.i(TAG, "Discovering services for " + deviceId);
        } else {
            Log.e(TAG, "No GATT connection for " + deviceId);
        }
    }

    public static void bluetoothReadCharacteristic(String deviceId, String serviceUuid, String characteristicUuid) {
        if (!DalaBleState.isValidDeviceId(deviceId)) {
            nativeBluetoothOperationError(String.valueOf(deviceId), "read_characteristic", "invalid_device_id");
            return;
        }
        if (!DalaBleState.isValidUuid(serviceUuid) || !DalaBleState.isValidUuid(characteristicUuid)) {
            nativeBluetoothOperationError(String.valueOf(deviceId), "read_characteristic", "invalid_uuid");
            return;
        }
        BluetoothGatt gatt = gattConnections.get(deviceId);
        if (gatt == null) {
            nativeBluetoothOperationError(String.valueOf(deviceId), "read_characteristic", "not_connected");
            Log.e(TAG, "No GATT connection for " + deviceId);
            return;
        }

        BluetoothGattService service = gatt.getService(UUID.fromString(serviceUuid));
        if (service == null) {
            nativeBluetoothOperationError(String.valueOf(deviceId), "read_characteristic", "service_not_found");
            Log.e(TAG, "Service not found: " + serviceUuid);
            return;
        }

        BluetoothGattCharacteristic characteristic = service.getCharacteristic(UUID.fromString(characteristicUuid));
        if (characteristic == null) {
            nativeBluetoothOperationError(String.valueOf(deviceId), "read_characteristic", "characteristic_not_found");
            Log.e(TAG, "Characteristic not found: " + characteristicUuid);
            return;
        }

        try {
            gatt.readCharacteristic(characteristic);
            Log.d(TAG, "Reading characteristic " + characteristicUuid);
        } catch (SecurityException e) {
            nativeBluetoothOperationError(String.valueOf(deviceId), "read_characteristic", "permission_denied");
            Log.e(TAG, "Permission denied for read", e);
        }
    }

    public static void bluetoothWriteCharacteristic(String deviceId, String serviceUuid,
                                                   String characteristicUuid, byte[] value) {
        if (!DalaBleState.isValidDeviceId(deviceId)) {
            nativeBluetoothOperationError(String.valueOf(deviceId), "write_characteristic", "invalid_device_id");
            return;
        }
        if (!DalaBleState.isValidUuid(serviceUuid) || !DalaBleState.isValidUuid(characteristicUuid)) {
            nativeBluetoothOperationError(String.valueOf(deviceId), "write_characteristic", "invalid_uuid");
            return;
        }
        BluetoothGatt gatt = gattConnections.get(deviceId);
        if (gatt == null) {
            nativeBluetoothOperationError(String.valueOf(deviceId), "write_characteristic", "not_connected");
            Log.e(TAG, "No GATT connection for " + deviceId);
            return;
        }

        BluetoothGattService service = gatt.getService(UUID.fromString(serviceUuid));
        if (service == null) {
            Log.e(TAG, "Service not found: " + serviceUuid);
            return;
        }

        BluetoothGattCharacteristic characteristic = service.getCharacteristic(UUID.fromString(characteristicUuid));
        if (characteristic == null) {
            Log.e(TAG, "Characteristic not found: " + characteristicUuid);
            return;
        }

        try {
            characteristic.setValue(value);
            gatt.writeCharacteristic(characteristic);
            Log.d(TAG, "Writing characteristic " + characteristicUuid);
        } catch (SecurityException e) {
            Log.e(TAG, "Permission denied for write", e);
        }
    }

    public static void bluetoothSubscribe(String deviceId, String serviceUuid, String characteristicUuid) {
        BluetoothGatt gatt = gattConnections.get(deviceId);
        if (gatt == null) {
            Log.e(TAG, "No GATT connection for " + deviceId);
            return;
        }

        BluetoothGattService service = gatt.getService(UUID.fromString(serviceUuid));
        if (service == null) {
            Log.e(TAG, "Service not found: " + serviceUuid);
            return;
        }

        BluetoothGattCharacteristic characteristic = service.getCharacteristic(UUID.fromString(characteristicUuid));
        if (characteristic == null) {
            Log.e(TAG, "Characteristic not found: " + characteristicUuid);
            return;
        }

        try {
            // Enable notifications locally
            gatt.setCharacteristicNotification(characteristic, true);

            // Write to descriptor to enable notifications on the device
            // This is typically the Client Characteristic Configuration Descriptor (0x2902)
            BluetoothGattDescriptor descriptor = characteristic.getDescriptor(
                    UUID.fromString("00002902-0000-1000-8000-00805f9b34fb"));
            if (descriptor != null) {
                descriptor.setValue(BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE);
                gatt.writeDescriptor(descriptor);
            }

            Log.d(TAG, "Subscribed to characteristic " + characteristicUuid);
        } catch (SecurityException e) {
            Log.e(TAG, "Permission denied for subscribe", e);
        }
    }

    public static void bluetoothUnsubscribe(String deviceId, String serviceUuid, String characteristicUuid) {
        BluetoothGatt gatt = gattConnections.get(deviceId);
        if (gatt == null) {
            Log.e(TAG, "No GATT connection for " + deviceId);
            return;
        }

        BluetoothGattService service = gatt.getService(UUID.fromString(serviceUuid));
        if (service == null) {
            Log.e(TAG, "Service not found: " + serviceUuid);
            return;
        }

        BluetoothGattCharacteristic characteristic = service.getCharacteristic(UUID.fromString(characteristicUuid));
        if (characteristic == null) {
            Log.e(TAG, "Characteristic not found: " + characteristicUuid);
            return;
        }

        try {
            gatt.setCharacteristicNotification(characteristic, false);

            BluetoothGattDescriptor descriptor = characteristic.getDescriptor(
                    UUID.fromString("00002902-0000-1000-8000-00805f9b34fb"));
            if (descriptor != null) {
                descriptor.setValue(BluetoothGattDescriptor.DISABLE_NOTIFICATION_VALUE);
                gatt.writeDescriptor(descriptor);
            }

            Log.d(TAG, "Unsubscribed from characteristic " + characteristicUuid);
        } catch (SecurityException e) {
            Log.e(TAG, "Permission denied for unsubscribe", e);
        }
    }

    // ============================================================================
    // WiFi Methods
    // ============================================================================

    private static WifiManager wifiManager;
    private static BroadcastReceiver wifiScanReceiver;
    private static final DalaWifiState.ScanState wifiScanState = new DalaWifiState.ScanState();

    private static WifiManager getWifiManager() {
        if (wifiManager == null) {
            wifiManager = (WifiManager) context.getApplicationContext().getSystemService(Context.WIFI_SERVICE);
        }
        return wifiManager;
    }

    /**
     * Get current WiFi connection info as JSON string
     * Returns: {"connected": boolean, "ssid": string, "bssid": string, "ip": string, "rssi": int}
     */
    public static String getWifiInfo() {
        WifiManager wm = getWifiManager();
        if (wm == null) {
            return DalaWifiState.disconnectedInfoJson();
        }

        try {
            WifiInfo info = wm.getConnectionInfo();
            if (info == null || info.getNetworkId() == -1) {
                return DalaWifiState.disconnectedInfoJson();
            }

            String ssid = info.getSSID();
            if (ssid != null && ssid.startsWith(\"\"\") && ssid.endsWith(\"\"\")) {
                ssid = ssid.substring(1, ssid.length() - 1);
            }
            if (ssid == null || "<unknown ssid>".equals(ssid)) ssid = "";

            String bssid = info.getBSSID();
            if (bssid == null) bssid = "";
            int ip = info.getIpAddress();
            int rssi = info.getRssi();
            String ipStr = String.format("%d.%d.%d.%d",
                    (ip & 0xff), ((ip >> 8) & 0xff), ((ip >> 16) & 0xff), ((ip >> 24) & 0xff));
            String json = DalaWifiState.connectedInfoJson(ssid, bssid, ipStr, rssi);
            return json;
        } catch (SecurityException e) {
            Log.e(TAG, "Permission denied for getWifiInfo", e);
            return DalaWifiState.disconnectedInfoJson();
        } catch (Exception e) {
            Log.e(TAG, "Error getting wifi info", e);
            return DalaWifiState.disconnectedInfoJson();
        }
    }

    /**
     * Start WiFi scan
     * Requires ACCESS_FINE_LOCATION or ACCESS_COARSE_LOCATION permission
     */
    public static void startWifiScan() {
        WifiManager wm = getWifiManager();
        if (wm == null) {
            nativeWifiScanError("wifi_unavailable");
            Log.e(TAG, "WifiManager is null");
            return;
        }

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                if (context.checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION)
                        != PackageManager.PERMISSION_GRANTED &&
                    context.checkSelfPermission(android.Manifest.permission.ACCESS_COARSE_LOCATION)
                        != PackageManager.PERMISSION_GRANTED) {
                    nativeWifiScanError("location_permission_required");
                    Log.e(TAG, "Location permission required for WiFi scan");
                    return;
                }
            }

            final long generation = DalaWifiState.startScan(wifiScanState);
            if (wifiScanReceiver != null) {
                try { context.unregisterReceiver(wifiScanReceiver); } catch (Exception ignored) {}
                wifiScanReceiver = null;
                wifiScanState.receiverRegistered = false;
            }

            wifiScanReceiver = new BroadcastReceiver() {
                @Override
                public void onReceive(Context ctx, Intent intent) {
                    String action = intent.getAction();
                    if (!WifiManager.SCAN_RESULTS_AVAILABLE_ACTION.equals(action)) return;
                    if (!DalaWifiState.shouldDeliverScan(wifiScanState, generation)) return;
                    boolean success = intent.getBooleanExtra(WifiManager.EXTRA_RESULTS_UPDATED, false);
                    try {
                        if (success) {
                            List<android.net.wifi.ScanResult> results = wm.getScanResults();
                            java.util.ArrayList<String[]> rows = new java.util.ArrayList<>();
                            if (results != null) {
                                for (android.net.wifi.ScanResult result : results) {
                                    rows.add(new String[] {
                                            result.SSID == null ? "" : result.SSID,
                                            result.BSSID == null ? "" : result.BSSID,
                                            String.valueOf(result.level),
                                            result.capabilities == null ? "" : result.capabilities
                                    });
                                }
                            }
                            nativeWifiScanResult(DalaWifiState.buildScanResultsJson(rows));
                        } else {
                            nativeWifiScanError("scan_failed");
                        }
                    } catch (Exception e) {
                        nativeWifiScanError("scan_exception");
                    } finally {
                        DalaWifiState.finishScan(wifiScanState, generation);
                        if (wifiScanReceiver != null) {
                            try { context.unregisterReceiver(wifiScanReceiver); } catch (Exception ignored) {}
                            wifiScanReceiver = null;
                        }
                        wifiScanState.receiverRegistered = false;
                    }
                }
            };
            IntentFilter filter = new IntentFilter(WifiManager.SCAN_RESULTS_AVAILABLE_ACTION);
            context.registerReceiver(wifiScanReceiver, filter);
            wifiScanState.receiverRegistered = true;

            boolean started = wm.startScan();
            Log.d(TAG, "WiFi scan started: " + started);
            if (!started) {
                DalaWifiState.finishScan(wifiScanState, generation);
                try { context.unregisterReceiver(wifiScanReceiver); } catch (Exception ignored) {}
                wifiScanReceiver = null;
                wifiScanState.receiverRegistered = false;
                nativeWifiScanError("scan_start_failed");
            }
        } catch (SecurityException e) {
            nativeWifiScanError("permission_denied");
            Log.e(TAG, "Permission denied for startWifiScan", e);
        } catch (Exception e) {
            nativeWifiScanError("scan_exception");
            Log.e(TAG, "Error starting WiFi scan", e);
        }
    }

    /**
     * Enable or disable WiFi
     * Requires CHANGE_WIFI_STATE permission
     */
    public static void setWifiEnabled(boolean enabled) {
        WifiManager wm = getWifiManager();
        if (wm == null) {
            Log.e(TAG, "WifiManager is null");
            return;
        }

        try {
            boolean success = wm.setWifiEnabled(enabled);
            Log.d(TAG, "WiFi " + (enabled ? "enabled" : "disabled") + ": " + success);
        } catch (SecurityException e) {
            Log.e(TAG, "Permission denied for setWifiEnabled", e);
        }
    }

    // ========================================================================
    // Locale / Language / Region
    // ========================================================================

    /**
     * Get the current locale identifier (e.g. "en_US", "fr_FR").
     * Uses Locale.getDefault().toString().
     */
    public static String getLocale() {
        try {
            java.util.Locale locale = java.util.Locale.getDefault();
            String localeStr = locale.toString();
            Log.d(TAG, "getLocale: " + localeStr);
            return localeStr;
        } catch (Exception e) {
            Log.e(TAG, "Error getting locale", e);
            return "";
        }
    }

    /**
     * Get the current language code (e.g. "en", "fr").
     * Uses Locale.getDefault().getLanguage().
     */
    public static String getLanguage() {
        try {
            java.util.Locale locale = java.util.Locale.getDefault();
            String lang = locale.getLanguage();
            Log.d(TAG, "getLanguage: " + lang);
            return lang;
        } catch (Exception e) {
            Log.e(TAG, "Error getting language", e);
            return "";
        }
    }

    /**
     * Get the current region/country code (e.g. "US", "FR").
     * Uses Locale.getDefault().getCountry().
     */
    public static String getRegion() {
        try {
            java.util.Locale locale = java.util.Locale.getDefault();
            String country = locale.getCountry();
            Log.d(TAG, "getRegion: " + country);
            return country;
        } catch (Exception e) {
            Log.e(TAG, "Error getting region", e);
            return "";
        }
    }

    // ========================================================================
    // Wakelock
    // ========================================================================

    private static PowerManager.WakeLock wakeLock = null;

    /**
     * Enable wakelock to keep the screen on
     * Requires WAKE_LOCK permission
     */
    public static void wakelockEnable() {
        try {
            Context context = getContext();
            if (context == null) {
                Log.e(TAG, "Context is null in wakelockEnable");
                return;
            }
            PowerManager pm = (PowerManager) context.getSystemService(Context.POWER_SERVICE);
            if (pm == null) {
                Log.e(TAG, "PowerManager is null");
                return;
            }
            if (wakeLock == null) {
                wakeLock = pm.newWakeLock(PowerManager.SCREEN_BRIGHT_WAKE_LOCK | PowerManager.ACQUIRE_CAUSES_WAKEUP,
                        "Dala::WakeLock");
            }
            if (!wakeLock.isHeld()) {
                wakeLock.acquire();
                Log.d(TAG, "Wakelock enabled");
            }
        } catch (SecurityException e) {
            Log.e(TAG, "Permission denied for wakelockEnable", e);
        }
    }

    /**
     * Disable wakelock to allow the screen to sleep
     */
    public static void wakelockDisable() {
        if (wakeLock != null && wakeLock.isHeld()) {
            try {
                wakeLock.release();
                Log.d(TAG, "Wakelock disabled");
            } catch (Exception e) {
                Log.e(TAG, "Error releasing wakelock", e);
            }
        }
    }

    /**
     * Check if wakelock is currently enabled
     */
    public static boolean wakelockIsEnabled() {
        return wakeLock != null && wakeLock.isHeld();
    }

    // ========================================================================
    // Motion Sensors (Accelerometer / Gyroscope)
    // ========================================================================

    public static boolean isMotionAvailable() {
        if (sensorManager == null) {
            sensorManager = (SensorManager) appContext.getSystemService(Context.SENSOR_SERVICE);
        }
        if (sensorManager == null) return false;
        return sensorManager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) != null ||
               sensorManager.getDefaultSensor(Sensor.TYPE_GYROSCOPE) != null;
    }

    public static void startMotionSensors(List<String> sensors, int intervalMs) {
        if (sensorManager == null) {
            sensorManager = (SensorManager) appContext.getSystemService(Context.SENSOR_SERVICE);
        }
        if (sensorManager == null) {
            Log.e(TAG, "SensorManager not available");
            return;
        }

        synchronized (motionLock) {
            motionIntervalMs = intervalMs;
            wantAccel = sensors.contains("accelerometer");
            wantGyro = sensors.contains("gyro");

            if (motionRunning) {
                stopMotionSensors();
            }

            final int delayUs = intervalMs * 1000; // convert ms to microseconds

            if (wantAccel) {
                accelerometer = sensorManager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER);
                if (accelerometer != null) {
                    sensorManager.registerListener(motionEventListener, accelerometer, delayUs);
                }
            }

            if (wantGyro) {
                gyroscope = sensorManager.getDefaultSensor(Sensor.TYPE_GYROSCOPE);
                if (gyroscope != null) {
                    sensorManager.registerListener(motionEventListener, gyroscope, delayUs);
                }
            }

            motionRunning = true;
            Log.i(TAG, "Motion sensors started (interval=" + intervalMs + "ms)");
        }
    }

    public static void stopMotionSensors() {
        synchronized (motionLock) {
            sensorManager.unregisterListener(motionEventListener);
            motionRunning = false;
            Log.i(TAG, "Motion sensors stopped");
        }
    }

    private static final SensorEventListener motionEventListener = new SensorEventListener() {
        @Override
        public void onSensorChanged(SensorEvent event) {
            synchronized (motionLock) {
                long now = System.currentTimeMillis();
                if (event.sensor.getType() == Sensor.TYPE_ACCELEROMETER) {
                    lastAx = event.values[0];
                    lastAy = event.values[1];
                    lastAz = event.values[2];
                    lastMotionTimestamp = now;
                } else if (event.sensor.getType() == Sensor.TYPE_GYROSCOPE) {
                    lastGx = event.values[0];
                    lastGy = event.values[1];
                    lastGz = event.values[2];
                    lastMotionTimestamp = now;
                }
                // Deliver combined data at interval
                nativeMotionData(lastAx, lastAy, lastAz, lastGx, lastGy, lastGz, lastMotionTimestamp);
            }
        }

        @Override
        public void onAccuracyChanged(Sensor sensor, int accuracy) {
            // Not needed
        }
    };

    // ========================================================================
    // NFC
    // ========================================================================

    public static boolean isNFCAvailable() {
        if (nfcAdapter == null) {
            nfcAdapter = NfcAdapter.getDefaultAdapter(appContext);
        }
        return nfcAdapter != null && nfcAdapter.isEnabled();
    }

    private static final DalaNfcParser.ScanState nfcScanState = new DalaNfcParser.ScanState();

    public static void startNFCScan(Activity activity) {
        if (nfcAdapter == null) {
            nfcAdapter = NfcAdapter.getDefaultAdapter(appContext);
        }
        if (nfcAdapter == null) {
            Log.e(TAG, "NFC not available");
            nativeNFCError("NFC not available on this device");
            return;
        }
        if (!nfcAdapter.isEnabled()) {
            Log.e(TAG, "NFC is disabled");
            nativeNFCError("NFC is disabled");
            return;
        }

        try {
            if (nfcScanning) {
                try { nfcAdapter.disableForegroundDispatch(activity); } catch (Exception ignored) {}
                nfcScanning = false;
                DalaNfcParser.stop(nfcScanState);
            }
            IntentFilter ndefFilter = new IntentFilter(NfcAdapter.ACTION_NDEF_DISCOVERED);
            try {
                ndefFilter.addDataType("*/*");
            } catch (IntentFilter.MalformedMimeTypeException e) {
                Log.e(TAG, "Failed to add MIME type", e);
            }
            nfcAdapter.enableForegroundDispatch(activity,
                PendingIntent.getActivity(activity, 0, new Intent(activity, activity.getClass()).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                    PendingIntent.FLAG_MUTABLE),
                new IntentFilter[]{ndefFilter},
                null);
            nfcScanning = true;
            DalaNfcParser.start(nfcScanState);
            Log.i(TAG, "NFC scan started");
        } catch (Exception e) {
            nfcScanning = false;
            DalaNfcParser.stop(nfcScanState);
            Log.e(TAG, "Failed to start NFC scan", e);
            nativeNFCError(e.getMessage() == null ? "nfc_start_failed" : e.getMessage());
        }
    }

    public static void stopNFCScan(Activity activity) {
        if (nfcAdapter == null) return;
        try {
            if (nfcScanning) {
                nfcAdapter.disableForegroundDispatch(activity);
            }
        } catch (Exception e) {
            Log.e(TAG, "Failed to stop NFC scan", e);
        } finally {
            nfcScanning = false;
            DalaNfcParser.stop(nfcScanState);
            Log.i(TAG, "NFC scan stopped");
        }
    }

    public static void handleNFCIntent(Intent intent) {
        if (intent == null) return;
        String action = intent.getAction();
        if (NfcAdapter.ACTION_NDEF_DISCOVERED.equals(action) ||
            NfcAdapter.ACTION_TAG_DISCOVERED.equals(action) ||
            NfcAdapter.ACTION_TECH_DISCOVERED.equals(action)) {
            Tag tag = intent.getParcelableExtra(NfcAdapter.EXTRA_TAG);
            if (tag != null) {
                String[] techList = tag.getTechList();
                String tech = (techList != null && techList.length > 0) ? techList[0] : "unknown";
                tech = tech.substring(tech.lastIndexOf('.') + 1);

                Ndef ndef = Ndef.get(tag);
                String payload = "";
                if (ndef != null) {
                    try {
                        ndef.connect();
                        NdefMessage msg = ndef.getNdefMessage();
                        if (msg != null && msg.getRecords().length > 0) {
                            android.nfc.NdefRecord rec = msg.getRecords()[0];
                            String type = "";
                            try { type = new String(rec.getType(), "US-ASCII"); } catch (Exception ignored) {}
                            byte[] payloadBytes = rec.getPayload();
                            if (payloadBytes == null) payloadBytes = new byte[0];
                            payload = DalaNfcParser.parsePayload(type, payloadBytes);
                        }
                        ndef.close();
                    } catch (Exception e) {
                        Log.e(TAG, "Failed to read NDEF", e);
                    }
                }
                nativeNFCTagDiscovered(tech, payload == null ? "" : payload);
            }
        }
    }
}
