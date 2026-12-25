import java.io.*;
import java.net.*;

/** Minimal SOCKS5 (CONNECT only) that runs on the phone; reachable only through adb. */
public class Socks {
  public static void main(String[] args) throws Exception {
    ServerSocket server = new ServerSocket(1080, 128, InetAddress.getByName("127.0.0.1"));
    while (true) {
      Socket client = server.accept();
      new Thread(() -> serve(client)).start();
    }
  }

  static void serve(Socket client) {
    try (Socket c = client; Socket remote = new Socket()) {
      DataInputStream in = new DataInputStream(c.getInputStream());
      OutputStream out = c.getOutputStream();
      in.readByte();
      in.readFully(new byte[in.readUnsignedByte()]);
      out.write(new byte[] {5, 0});
      byte[] head = new byte[4];
      in.readFully(head);
      if (head[1] != 1) return;
      String host;
      if (head[3] == 3) {
        byte[] name = new byte[in.readUnsignedByte()];
        in.readFully(name);
        host = new String(name, "US-ASCII");
      } else {
        byte[] ip = new byte[head[3] == 4 ? 16 : 4];
        in.readFully(ip);
        host = InetAddress.getByAddress(ip).getHostAddress();
      }
      remote.connect(new InetSocketAddress(host, in.readUnsignedShort()), 15000);
      out.write(new byte[] {5, 0, 0, 1, 0, 0, 0, 0, 0, 0});
      Thread up = new Thread(() -> pipe(c, remote));
      up.start();
      pipe(remote, c);
      up.join();
    } catch (Exception error) {
      System.out.println(error);
    }
  }

  static void pipe(Socket from, Socket to) {
    try {
      byte[] buffer = new byte[32768];
      InputStream in = from.getInputStream();
      OutputStream out = to.getOutputStream();
      for (int n; (n = in.read(buffer)) > 0; ) out.write(buffer, 0, n);
      to.shutdownOutput();
    } catch (IOException ignored) {
    }
  }
}
