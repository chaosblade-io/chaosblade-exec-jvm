/*
 * Copyright 2025 The ChaosBlade Authors
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */
package probe;

import com.sun.net.httpserver.HttpServer;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.lang.reflect.InvocationTargetException;
import java.net.HttpURLConnection;
import java.net.InetSocketAddress;
import java.net.URI;
import java.nio.charset.StandardCharsets;

public final class Probe {
  public static void main(String[] args) throws Exception {
    if (args.length > 0) {
      request(args[0]);
      return;
    }
    Class.forName("probe.Target");
    HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", 18080), 0);
    server.createContext("/call", exchange -> {
      String body;
      try {
        String target = exchange.getRequestURI().getPath().endsWith("/late") ? "LateTarget" : "Target";
        body = (String) Class.forName("probe." + target).getMethod("call").invoke(null);
      } catch (InvocationTargetException e) {
        body = "THREW:" + e.getCause().getMessage();
      } catch (ReflectiveOperationException e) {
        body = "PROBE_ERROR:" + e;
      }
      byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
      exchange.sendResponseHeaders(200, bytes.length);
      try (OutputStream out = exchange.getResponseBody()) {
        out.write(bytes);
      }
    });
    server.start();
  }

  private static void request(String url) throws Exception {
    HttpURLConnection connection = (HttpURLConnection) URI.create(url).toURL().openConnection();
    connection.setConnectTimeout(5000);
    connection.setReadTimeout(5000);
    try {
      int status = connection.getResponseCode();
      if (status != 200) {
        throw new IllegalStateException("Unexpected HTTP status: " + status);
      }
      try (InputStream input = connection.getInputStream()) {
        ByteArrayOutputStream body = new ByteArrayOutputStream();
        byte[] buf = new byte[4096];
        int count;
        while ((count = input.read(buf)) != -1) {
          body.write(buf, 0, count);
        }
        System.out.println(body.toString(StandardCharsets.UTF_8.name()));
      }
    } finally {
      connection.disconnect();
    }
  }
}

final class Target {
  public static String call() {
    return "NORMAL";
  }
}

final class LateTarget {
  public static String call() {
    return "NORMAL";
  }
}
