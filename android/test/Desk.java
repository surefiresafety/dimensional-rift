import ie.dimensionalrift.app.Relay;
import java.io.*; import java.nio.charset.StandardCharsets;
/** Runs the app's room code on a computer: commands in on stdin, events out on stdout, tab between the parts. */
public final class Desk { public static void main(String[] x) throws Exception {
  PrintStream o = new PrintStream(System.out, true, "UTF-8"); Relay r = new Relay((k, a, b) -> { synchronized (o) { o.println(k + "\t" + a + "\t" + b); } });
  BufferedReader in = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8)); String l;
  while ((l = in.readLine()) != null) { int t = l.indexOf('\t'); String c = t < 0 ? l : l.substring(0, t), a = t < 0 ? "" : l.substring(t + 1); switch (c) { case "host": r.host(a); break; case "join": r.join(a); break; case "find": r.find(); break; case "send": r.send(a); break; case "leave": r.leave(); break; default: } } } }
