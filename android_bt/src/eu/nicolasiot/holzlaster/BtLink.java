package eu.nicolasiot.holzlaster;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothDevice;
import android.bluetooth.BluetoothGatt;
import android.bluetooth.BluetoothGattCallback;
import android.bluetooth.BluetoothManager;
import android.bluetooth.BluetoothProfile;
import android.bluetooth.BluetoothServerSocket;
import android.bluetooth.BluetoothSocket;
import android.bluetooth.le.AdvertiseCallback;
import android.bluetooth.le.AdvertiseData;
import android.bluetooth.le.AdvertiseSettings;
import android.bluetooth.le.BluetoothLeAdvertiser;
import android.bluetooth.le.BluetoothLeScanner;
import android.bluetooth.le.ScanCallback;
import android.bluetooth.le.ScanFilter;
import android.bluetooth.le.ScanRecord;
import android.bluetooth.le.ScanResult;
import android.bluetooth.le.ScanSettings;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.Build;
import android.util.Log;

import java.io.IOException;
import java.util.Collections;

/**
 * Bluetooth-Verbindung zweier Handys ohne Koppeln.
 *
 * Der Gastgeber öffnet einen L2CAP-Kanal und funkt dessen Nummer (PSM) samt Spielkennung
 * per BLE aus. Der Gast sucht danach und verbindet sich direkt. Der QR-Code enthält nur
 * die Kennung. Wird aus GDScript über JavaClassWrapper bedient, deshalb alles statisch
 * und ohne Rückrufe: GDScript fragt state() und take() in jedem Bild ab.
 */
@SuppressLint("MissingPermission")
public class BtLink {
    private static final String TAG = "HolzlasterBt";
    private static final int COMPANY = 0xFFFF; // für Tests reservierte Kennung
    private static final byte[] MAGIC = {'H', 'L', 'Z'};

    public static final int IDLE = 0, WAITING = 1, CONNECTING = 2, CONNECTED = 3, LOST = 4;

    private static final Object lock = new Object();
    private static Activity activity;
    private static BluetoothAdapter adapter;
    private static volatile int state = IDLE;
    private static volatile String info = "";
    /** Jede Aktion bekommt eine Nummer; Rückrufe und Threads älterer Aktionen werden ignoriert. */
    private static volatile int run = 0;

    private static BluetoothServerSocket server;
    private static AdvertiseCallback advert;
    private static ScanCallback scan;
    private static BluetoothSocket socket;
    private static BluetoothGatt gatt;
    private static Frames.Outbox out;
    private static Frames.Inbox in;

    public static void init(Activity a) {
        activity = a;
        BluetoothManager m = (BluetoothManager) a.getSystemService(Context.BLUETOOTH_SERVICE);
        adapter = m == null ? null : m.getAdapter();
    }

    /** 0 bereit, 1 nicht unterstützt, 2 Erlaubnis fehlt, 3 Bluetooth ist aus */
    public static int ready() {
        try {
            if (adapter == null || Build.VERSION.SDK_INT < 31
                    || !activity.getPackageManager().hasSystemFeature(PackageManager.FEATURE_BLUETOOTH_LE)) {
                return 1;
            }
            for (String p : permissions()) {
                if (activity.checkSelfPermission(p) != PackageManager.PERMISSION_GRANTED) {
                    return 2;
                }
            }
            return adapter.isEnabled() ? 0 : 3;
        } catch (RuntimeException e) {
            Log.w(TAG, "ready", e);
            return 1;
        }
    }

    private static String[] permissions() {
        return new String[] {"android.permission.BLUETOOTH_SCAN", "android.permission.BLUETOOTH_CONNECT",
                "android.permission.BLUETOOTH_ADVERTISE"};
    }

    public static void askPermission() {
        activity.runOnUiThread(() -> activity.requestPermissions(permissions(), 4711));
    }

    public static void askEnable() {
        activity.runOnUiThread(() -> {
            try {
                activity.startActivity(new Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE));
            } catch (RuntimeException e) {
                Log.w(TAG, "askEnable", e);
            }
        });
    }

    public static int state() {
        return state;
    }

    public static String info() {
        return info;
    }

    /** Spiel anbieten. id = Kennung aus dem QR-Code, net = Netzversion */
    public static void host(int id, int net) {
        final int me = begin();
        try {
            final BluetoothServerSocket s = adapter.listenUsingInsecureL2capChannel();
            final int psm = s.getPsm();
            byte[] d = {MAGIC[0], MAGIC[1], MAGIC[2], (byte) net, (byte) (id >> 8), (byte) id, (byte) (psm >> 8), (byte) psm};
            AdvertiseSettings set = new AdvertiseSettings.Builder()
                    .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY)
                    .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_HIGH)
                    .setConnectable(true).build();
            AdvertiseData data = new AdvertiseData.Builder().setIncludeDeviceName(false)
                    .addManufacturerData(COMPANY, d).build();
            AdvertiseCallback cb = new AdvertiseCallback() {
                @Override
                public void onStartFailure(int code) {
                    if (me == run) {
                        fail(me, "Aussenden nicht möglich (" + code + ")");
                    }
                }
            };
            BluetoothLeAdvertiser adv = adapter.getBluetoothLeAdvertiser();
            if (adv == null) {
                s.close();
                fail(me, "Dieses Handy kann kein Bluetooth-Spiel eröffnen");
                return;
            }
            synchronized (lock) {
                server = s;
                advert = cb;
            }
            adv.startAdvertising(set, data, cb);
            state = WAITING;
            thread("accept", () -> {
                try {
                    BluetoothSocket c = s.accept();
                    if (me != run) {
                        close(c);
                        return;
                    }
                    quiet();
                    open(me, c);
                } catch (IOException e) {
                    if (me == run) {
                        fail(me, "Warten abgebrochen: " + e.getMessage());
                    }
                }
            });
        } catch (IOException | RuntimeException e) {
            Log.w(TAG, "host", e);
            fail(me, "Bluetooth-Fehler: " + e.getMessage());
        }
    }

    /** Spiel suchen. id = 0 nimmt das erste gefundene. */
    public static void scan(int id, int net) {
        final int me = begin();
        try {
            BluetoothLeScanner sc = adapter.getBluetoothLeScanner();
            if (sc == null) {
                fail(me, "Bluetooth ist aus");
                return;
            }
            ScanCallback cb = new ScanCallback() {
                private boolean taken = false;

                @Override
                public void onScanResult(int type, ScanResult r) {
                    ScanRecord rec = r.getScanRecord();
                    byte[] d = rec == null ? null : rec.getManufacturerSpecificData(COMPANY);
                    if (me != run || taken || d == null || d.length < 8) {
                        return;
                    }
                    int gotId = (d[4] & 255) << 8 | (d[5] & 255);
                    if (id != 0 && gotId != id) {
                        return;
                    }
                    if (d[3] != (byte) net) {
                        info = "version";
                        return;
                    }
                    taken = true;
                    quiet();
                    connect(me, r.getDevice(), (d[6] & 255) << 8 | (d[7] & 255));
                }

                @Override
                public void onScanFailed(int code) {
                    if (me == run) {
                        fail(me, "Suche nicht möglich (" + code + ")");
                    }
                }
            };
            synchronized (lock) {
                scan = cb;
            }
            ScanFilter f = new ScanFilter.Builder().setManufacturerData(COMPANY, MAGIC, new byte[] {-1, -1, -1}).build();
            sc.startScan(Collections.singletonList(f),
                    new ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build(), cb);
            state = WAITING;
        } catch (RuntimeException e) {
            Log.w(TAG, "scan", e);
            fail(me, "Bluetooth-Fehler: " + e.getMessage());
        }
    }

    private static void connect(int me, BluetoothDevice dev, int psm) {
        state = CONNECTING;
        thread("connect", () -> {
            for (int k = 0; k < 3 && me == run; k++) {
                BluetoothSocket s = null;
                try {
                    s = dev.createInsecureL2capChannel(psm);
                    synchronized (lock) {
                        if (me != run) {
                            close(s);
                            return;
                        }
                        socket = s;
                    }
                    s.connect();
                    if (me != run) {
                        close(s);
                        return;
                    }
                    open(me, s);
                    hurry(me, dev);
                    return;
                } catch (IOException | RuntimeException e) {
                    Log.w(TAG, "connect " + k, e);
                    close(s);
                    sleep(400);
                }
            }
            fail(me, "Gefunden, aber Verbindung fehlgeschlagen");
        });
    }

    /** Kurzes Verbindungsintervall anfordern, sonst liegen bis zu 50 ms zwischen zwei Paketen. */
    private static void hurry(int me, BluetoothDevice dev) {
        try {
            BluetoothGatt g = dev.connectGatt(activity, false, new BluetoothGattCallback() {
                @Override
                public void onConnectionStateChange(BluetoothGatt gt, int status, int st) {
                    if (st == BluetoothProfile.STATE_CONNECTED) {
                        gt.requestConnectionPriority(BluetoothGatt.CONNECTION_PRIORITY_HIGH);
                    }
                }
            }, BluetoothDevice.TRANSPORT_LE);
            synchronized (lock) {
                if (me == run) {
                    gatt = g;
                } else if (g != null) {
                    g.close();
                }
            }
        } catch (RuntimeException e) {
            Log.w(TAG, "hurry", e); // nur langsamer, kein Abbruch
        }
    }

    private static void open(int me, BluetoothSocket s) throws IOException {
        final Frames.Outbox o = new Frames.Outbox();
        final Frames.Inbox i = new Frames.Inbox();
        synchronized (lock) {
            if (me != run) {
                close(s);
                return;
            }
            socket = s;
            out = o;
            in = i;
            state = CONNECTED;
        }
        thread("read", () -> {
            try {
                i.pump(s.getInputStream());
            } catch (IOException | RuntimeException e) {
                Log.i(TAG, "read: " + e.getMessage());
            }
            lost(me);
        });
        thread("write", () -> {
            try {
                o.pump(s.getOutputStream());
            } catch (IOException | RuntimeException e) {
                Log.i(TAG, "write: " + e.getMessage());
            }
            lost(me);
        });
    }

    /** droppable: Nur das neueste solche Paket zählt, ältere wartende fallen weg. */
    public static void send(byte[] data, boolean droppable) {
        Frames.Outbox o = out;
        if (o != null && state == CONNECTED) {
            o.add(data, droppable);
        }
    }

    /** Alle angekommenen Pakete, jeweils mit 2 Byte Länge davor. */
    public static byte[] take() {
        Frames.Inbox i = in;
        return i == null ? new byte[0] : i.take();
    }

    public static void stop() {
        begin();
    }

    // ------------------------------------------------------------------

    /** Alles Laufende beenden und neue Nummer vergeben. */
    private static int begin() {
        int me;
        synchronized (lock) {
            me = ++run;
        }
        quiet();
        shut();
        state = IDLE;
        info = "";
        in = null;
        return me;
    }

    private static void fail(int me, String why) {
        synchronized (lock) {
            if (me != run) {
                return;
            }
            info = why;
            state = LOST;
        }
        quiet();
        shut();
    }

    private static void lost(int me) {
        synchronized (lock) {
            if (me != run || state != CONNECTED) {
                return;
            }
            state = LOST;
        }
        shut();
    }

    /** Aussenden und Suchen beenden, eine offene Verbindung bleibt. */
    private static void quiet() {
        BluetoothServerSocket s;
        AdvertiseCallback a;
        ScanCallback c;
        synchronized (lock) {
            s = server;
            a = advert;
            c = scan;
            server = null;
            advert = null;
            scan = null;
        }
        try {
            if (a != null && adapter.getBluetoothLeAdvertiser() != null) {
                adapter.getBluetoothLeAdvertiser().stopAdvertising(a);
            }
            if (c != null && adapter.getBluetoothLeScanner() != null) {
                adapter.getBluetoothLeScanner().stopScan(c);
            }
        } catch (RuntimeException e) {
            Log.w(TAG, "quiet", e);
        }
        close(s);
    }

    private static void shut() {
        BluetoothSocket s;
        BluetoothGatt g;
        Frames.Outbox o;
        synchronized (lock) {
            s = socket;
            g = gatt;
            o = out;
            socket = null;
            gatt = null;
            out = null;
        }
        if (o != null) {
            o.close();
        }
        close(s);
        try {
            if (g != null) {
                g.disconnect();
                g.close();
            }
        } catch (RuntimeException e) {
            Log.w(TAG, "shut", e);
        }
    }

    private static void close(java.io.Closeable c) {
        try {
            if (c != null) {
                c.close();
            }
        } catch (IOException | RuntimeException e) {
            Log.i(TAG, "close: " + e.getMessage());
        }
    }

    private static void thread(String name, Runnable r) {
        Thread t = new Thread(r, "HolzlasterBt-" + name);
        t.setDaemon(true);
        t.start();
    }

    private static void sleep(long ms) {
        try {
            Thread.sleep(ms);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }
}
