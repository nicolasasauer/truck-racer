package eu.nicolasiot.holzlaster;
import java.io.*;import java.util.*;
/** Zerstückelter Datenstrom, viele Größen, langsamer Funk. */
public class FramesTest {
    public static void main(String[] a) throws Exception {
        final Random r = new Random(4);
        final PipedOutputStream po = new PipedOutputStream();
        final PipedInputStream pi = new PipedInputStream(po, 777);
        InputStream chopped = new FilterInputStream(pi) {
            public int read(byte[] b, int o, int l) throws IOException { return super.read(b, o, Math.min(l, 1 + r.nextInt(300))); }
        };
        Frames.Outbox out = new Frames.Outbox(); Frames.Inbox in = new Frames.Inbox();
        new Thread(() -> { try { out.pump(po); po.close(); } catch (IOException e) { } }).start();
        Thread rd = new Thread(() -> { try { in.pump(chopped); } catch (IOException e) { } }); rd.start();
        List<byte[]> sent = new ArrayList<>(); ByteArrayOutputStream got = new ByteArrayOutputStream();
        for (int i = 0; i < 3000; i++) { byte[] d = new byte[i % 500 == 0 ? 9000 : r.nextInt(120)]; r.nextBytes(d); sent.add(d); out.add(d, false); if (i % 7 == 0) got.write(in.take()); }
        Thread.sleep(2500); got.write(in.take());
        byte[] g = got.toByteArray(); int at = 0, ok = 0;
        for (byte[] d : sent) { int len = (g[at] & 255) << 8 | (g[at + 1] & 255); if (len == d.length && Arrays.equals(d, Arrays.copyOfRange(g, at + 2, at + 2 + len))) ok++; at += 2 + len; }
        System.out.println("vollständig und in Reihenfolge: " + ok + "/3000, Rest " + (g.length - at));
        // Verfallbare Pakete stauen sich nicht
        Frames.Outbox slow = new Frames.Outbox(); final int[] n = {0}; final byte[] last = {0};
        OutputStream sl = new OutputStream() { public void write(int b) {} public void write(byte[] b, int o, int l) { n[0]++; last[0] = b[o + 2]; try { Thread.sleep(50); } catch (InterruptedException e) { } } };
        Thread w = new Thread(() -> { try { slow.pump(sl); } catch (IOException e) { } }); w.start();
        for (int i = 1; i <= 100; i++) { slow.add(new byte[] {(byte) i}, true); Thread.sleep(5); }
        Thread.sleep(150); System.out.println("langsamer Funk: " + n[0] + " statt 100 gesendet, letztes " + last[0]);
        slow.close(); System.exit(ok == 3000 && last[0] == 100 && n[0] < 30 ? 0 : 1);
    }
}
