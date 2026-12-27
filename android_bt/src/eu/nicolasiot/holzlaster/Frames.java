package eu.nicolasiot.holzlaster;

import java.io.ByteArrayOutputStream;
import java.io.EOFException;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.ArrayDeque;
import java.util.Iterator;

/** Pakete über einen Datenstrom: 2 Byte Länge + Inhalt. Ohne Android, damit testbar. */
public class Frames {
    static final int MAX = 60000;

    static class Outbox {
        private static class Item {
            byte[] data;
            boolean droppable;
        }

        private final ArrayDeque<Item> queue = new ArrayDeque<>();
        private boolean closed = false;

        synchronized void add(byte[] data, boolean droppable) {
            if (closed || data.length > MAX) {
                return;
            }
            if (droppable) { // Funk zu langsam: veraltete Positionen nicht aufstauen
                for (Iterator<Item> it = queue.iterator(); it.hasNext();) {
                    if (it.next().droppable) {
                        it.remove();
                    }
                }
            }
            Item i = new Item();
            i.data = data.clone();
            i.droppable = droppable;
            queue.add(i);
            notifyAll();
        }

        synchronized void close() {
            closed = true;
            notifyAll();
        }

        private synchronized byte[] next() {
            while (queue.isEmpty() && !closed) {
                try {
                    wait();
                } catch (InterruptedException e) {
                    closed = true;
                }
            }
            return queue.isEmpty() || closed ? null : queue.poll().data;
        }

        void pump(OutputStream o) throws IOException {
            for (byte[] d = next(); d != null; d = next()) {
                byte[] f = new byte[d.length + 2];
                f[0] = (byte) (d.length >> 8);
                f[1] = (byte) d.length;
                System.arraycopy(d, 0, f, 2, d.length);
                o.write(f);
                o.flush();
            }
        }
    }

    static class Inbox {
        private ByteArrayOutputStream ready = new ByteArrayOutputStream();

        void pump(InputStream in) throws IOException {
            byte[] buf = new byte[65536];
            int have = 0;
            while (true) {
                int n = in.read(buf, have, buf.length - have);
                if (n < 0) {
                    throw new EOFException("Ende");
                }
                have += n;
                int at = 0;
                while (have - at >= 2) {
                    int len = (buf[at] & 255) << 8 | (buf[at + 1] & 255);
                    if (len > MAX) {
                        throw new IOException("Paket zu groß");
                    }
                    if (have - at < 2 + len) {
                        break;
                    }
                    synchronized (this) {
                        ready.write(buf, at, 2 + len);
                    }
                    at += 2 + len;
                }
                if (at > 0) {
                    System.arraycopy(buf, at, buf, 0, have - at);
                    have -= at;
                }
            }
        }

        synchronized byte[] take() {
            if (ready.size() == 0) {
                return new byte[0];
            }
            byte[] b = ready.toByteArray();
            ready.reset();
            return b;
        }
    }
}
