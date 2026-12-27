package ie.dimensionalrift.app;

import java.io.BufferedInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.InterfaceAddress;
import java.net.NetworkInterface;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * A room on the local Wi-Fi. One tablet opens it; the others join. Each player's game says what it is
 * doing a few times a second, and the room passes the newest word from each player to everyone else.
 *
 * No Android code in here, so it can be tested on any computer.
 */
public final class Relay {
  public interface Out { void event(String kind, String a, String b); }

  static final int PORT = 47231, FIND_PORT = 47230, MAX_LINE = 16384, MAX_GUESTS = 5;
  private static final String ASK = "RIFT?1", ANSWER = "RIFT!1 ";
  private final Out out;
  private Room room; // guarded by this

  public Relay(Out out) { this.out = out; }

  /** Everything belonging to one stay in one room, so a late thread can never speak for a new one. */
  private final class Room {
    final String name; ServerSocket server; DatagramSocket finder; Link up; boolean over; int next = 1;
    final Map<String, Link> guests = new LinkedHashMap<>();
    Room(String name) { this.name = name; }

    void tell(String kind, String a, String b) { synchronized (this) { if (over) return; } out.event(kind, a, b); }

    /** From one player to all the others; the host's own game hears it directly. */
    void pass(String from, String body) {
      List<Link> to; synchronized (this) { to = new ArrayList<>(guests.values()); }
      for (Link g : to) if (!g.id.equals(from)) g.put(from, "M " + from + " " + body);
      if (!from.equals("p0")) tell("msg", from, body);
    }
    void gone(Link g) {
      List<Link> to; synchronized (this) { if (guests.get(g.id) != g) return; guests.remove(g.id); to = new ArrayList<>(guests.values()); }
      for (Link o : to) o.put(g.id, "L " + g.id);
      tell("left", g.id, "");
    }
    void end(String why) {
      List<Link> all; synchronized (this) { if (over) return; over = true; all = new ArrayList<>(guests.values()); guests.clear(); }
      if (up != null) all.add(up);
      try { if (server != null) server.close(); } catch (IOException e) { /* closing anyway */ }
      if (finder != null) finder.close();
      for (Link l : all) l.close();
      out.event("closed", why, "");
    }
  }

  /** One connection. If it falls behind it skips to the newest word from each player rather than queueing. */
  private static final class Link {
    final Socket socket; String id = ""; private final Map<String, String> waiting = new LinkedHashMap<>(); private boolean closed;
    Link(Socket s) throws IOException { socket = s; s.setTcpNoDelay(true); s.setSoTimeout(15000); }
    void put(String key, String line) { synchronized (waiting) { waiting.remove(key); waiting.put(key, line); waiting.notifyAll(); } }
    void close() { synchronized (waiting) { closed = true; waiting.notifyAll(); } try { socket.close(); } catch (IOException e) { /* closing anyway */ } }
    void write() {
      try {
        OutputStream o = socket.getOutputStream();
        while (true) {
          List<String> lines;
          synchronized (waiting) {
            if (waiting.isEmpty() && !closed) waiting.wait(4000);
            if (closed) return;
            lines = new ArrayList<>(waiting.values()); waiting.clear();
          }
          if (lines.isEmpty()) lines.add("."); // still here
          StringBuilder b = new StringBuilder(); for (String l : lines) b.append(l).append('\n');
          o.write(b.toString().getBytes(StandardCharsets.UTF_8)); o.flush();
        }
      } catch (IOException | InterruptedException e) { close(); }
    }
  }

  /** Reads one line, refusing one that is too long. Null at the end. */
  static String line(InputStream in) throws IOException {
    byte[] buf = new byte[512]; int n = 0, c;
    while ((c = in.read()) != -1) {
      if (c == '\n') return new String(buf, 0, n, StandardCharsets.UTF_8);
      if (n >= MAX_LINE) throw new IOException("line too long");
      if (n == buf.length) buf = java.util.Arrays.copyOf(buf, n * 2);
      buf[n++] = (byte) c;
    }
    return null;
  }

  private static void run(String name, Runnable r) { Thread t = new Thread(r, "rift-" + name); t.setDaemon(true); t.start(); }
  private static String clip(String s) { String t = s == null ? "" : s.replaceAll("[\\p{Cntrl}<>&\"']", "").trim(); return t.isEmpty() ? "Player" : t.substring(0, Math.min(14, t.length())); }
  /** Only ever the same house: never an address out on the internet. */
  static boolean near(InetAddress a) { return a.isSiteLocalAddress() || a.isLoopbackAddress() || a.isLinkLocalAddress(); }

  private Room fresh(String name) { Room old, r = new Room(name); synchronized (this) { old = room; room = r; } if (old != null) old.end(""); return r; }
  private synchronized Room current() { return room; }

  public void host(String name) {
    final Room r = fresh(clip(name));
    run("host", () -> {
      try {
        ServerSocket s = new ServerSocket(); s.setReuseAddress(true); s.bind(new InetSocketAddress(PORT));
        synchronized (r) { if (r.over) { s.close(); return; } r.server = s; }
        r.tell("id", "p0", ""); r.tell("room", address(), "");
        run("answer", () -> answer(r));
        while (true) { Socket c = s.accept(); if (!near(c.getInetAddress())) { c.close(); continue; } welcome(r, c); }
      } catch (IOException e) { r.end(r.server == null ? "Could not open a room. Close the game on this tablet and try again." : "The room closed."); }
    });
  }

  private void welcome(Room r, Socket c) {
    final Link g;
    try {
      g = new Link(c);
      synchronized (r) { if (r.over || r.guests.size() >= MAX_GUESTS) { c.close(); return; } g.id = "p" + r.next++; r.guests.put(g.id, g); }
    } catch (IOException e) { return; }
    g.put("I", "I " + g.id); run("write", g::write);
    run("read", () -> {
      try { InputStream in = new BufferedInputStream(c.getInputStream()); String l; while ((l = line(in)) != null) if (l.startsWith("{")) r.pass(g.id, l); }
      catch (IOException e) { /* they have gone */ }
      g.close(); r.gone(g);
    });
  }

  public void join(String at) {
    final Room r = fresh("");
    run("join", () -> {
      String why = "That is not a room on this Wi-Fi.";
      try {
        if (!at.matches("\\d{1,3}(\\.\\d{1,3}){3}")) throw new IOException("not an address");
        InetAddress a = InetAddress.getByName(at); if (!near(a)) throw new IOException("not on this Wi-Fi");
        Socket c = new Socket(); why = "Could not reach that room. Check that both tablets are on the same Wi-Fi.";
        c.connect(new InetSocketAddress(a, PORT), 4000);
        Link u = new Link(c); synchronized (r) { if (r.over) { c.close(); return; } r.up = u; }
        run("write", u::write);
        InputStream in = new BufferedInputStream(c.getInputStream()); String l; boolean in2 = false;
        while ((l = line(in)) != null) {
          if (l.startsWith("I ")) { in2 = true; why = "The room closed."; r.tell("id", l.substring(2), ""); }
          else if (l.startsWith("L ")) r.tell("left", l.substring(2), "");
          else if (l.startsWith("M ")) { int s = l.indexOf(' ', 2); if (s > 0) r.tell("msg", l.substring(2, s), l.substring(s + 1)); }
        }
        if (!in2) why = "That room is full.";
      } catch (IOException e) { /* why already says it */ }
      r.end(why);
    });
  }

  public void send(String body) {
    if (body == null || body.length() > MAX_LINE / 4 || !body.startsWith("{") || body.indexOf('\n') >= 0) return;
    Room r = current(); if (r == null) return; Link u;
    synchronized (r) { if (r.over) return; u = r.up; if (u == null && r.server == null) return; }
    if (u != null) u.put("me", body); else r.pass("p0", body);
  }

  public void leave() { Room r; synchronized (this) { r = room; room = null; } if (r != null) r.end(""); }

  /** Answers tablets that are looking for a room. */
  private void answer(Room r) {
    try (DatagramSocket d = new DatagramSocket(null)) {
      d.setReuseAddress(true); d.bind(new InetSocketAddress(FIND_PORT));
      synchronized (r) { if (r.over) return; r.finder = d; }
      byte[] buf = new byte[64], say = (ANSWER + r.name).getBytes(StandardCharsets.UTF_8);
      while (true) {
        DatagramPacket p = new DatagramPacket(buf, buf.length); d.receive(p);
        if (near(p.getAddress()) && new String(buf, 0, p.getLength(), StandardCharsets.UTF_8).equals(ASK)) d.send(new DatagramPacket(say, say.length, p.getAddress(), p.getPort()));
      }
    } catch (IOException e) { /* the room has closed, or the port is busy: the room number still works */ }
  }

  public void find() {
    run("find", () -> {
      Map<String, String> found = new LinkedHashMap<>();
      try (DatagramSocket d = new DatagramSocket()) {
        d.setBroadcast(true); d.setSoTimeout(250); byte[] ask = ASK.getBytes(StandardCharsets.UTF_8), buf = new byte[128];
        long end = System.nanoTime() + 3_000_000_000L, again = 0; int before = 0;
        while (System.nanoTime() < end) {
          if (System.nanoTime() > again) { again = System.nanoTime() + 700_000_000L; for (InetAddress a : around()) try { d.send(new DatagramPacket(ask, ask.length, a, FIND_PORT)); } catch (IOException e) { /* that way is shut */ } }
          DatagramPacket p = new DatagramPacket(buf, buf.length);
          try { d.receive(p); } catch (IOException e) { continue; }
          String s = new String(buf, 0, p.getLength(), StandardCharsets.UTF_8);
          if (s.startsWith(ANSWER) && near(p.getAddress()) && found.size() < 8) found.put(p.getAddress().getHostAddress(), clip(s.substring(ANSWER.length())));
          if (found.size() > before) { before = found.size(); out.event("found", json(found), ""); }
        }
      } catch (IOException e) { /* no network: nothing found */ }
      out.event("found", json(found), "");
    });
  }
  private static String json(Map<String, String> found) {
    StringBuilder b = new StringBuilder("[");
    for (Map.Entry<String, String> e : found.entrySet()) b.append(b.length() > 1 ? "," : "").append("{\"at\":\"").append(e.getKey()).append("\",\"name\":\"").append(e.getValue().replace("\\", "")).append("\"}");
    return b.append("]").toString();
  }

  /** Everywhere a room could be: the whole Wi-Fi, and the tablet sharing a hotspot. */
  private static Set<InetAddress> around() throws IOException {
    Set<InetAddress> all = new LinkedHashSet<>(); all.add(InetAddress.getByName("255.255.255.255"));
    for (NetworkInterface n : Collections.list(NetworkInterface.getNetworkInterfaces())) {
      if (!n.isUp()) continue;
      for (InterfaceAddress i : n.getInterfaceAddresses()) {
        if (!(i.getAddress() instanceof Inet4Address) || !near(i.getAddress())) continue;
        if (i.getBroadcast() != null) all.add(i.getBroadcast());
        byte[] b = i.getAddress().getAddress(); b[3] = 1; all.add(InetAddress.getByAddress(b));
      }
    }
    return all;
  }

  /** The number to type on another tablet when it cannot find the room by itself. */
  static String address() {
    String best = "";
    try {
      for (NetworkInterface n : Collections.list(NetworkInterface.getNetworkInterfaces())) {
        if (!n.isUp() || n.isLoopback()) continue; boolean wifi = n.getName().matches("(wlan|swlan|ap|softap).*");
        for (InetAddress a : Collections.list(n.getInetAddresses())) if (a instanceof Inet4Address && a.isSiteLocalAddress() && (best.isEmpty() || wifi)) best = a.getHostAddress();
      }
    } catch (IOException e) { /* no number to show */ }
    return best;
  }
}
