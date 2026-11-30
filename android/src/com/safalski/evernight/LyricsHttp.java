package com.safalski.evernight;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
public class LyricsHttp {
    public static String get(String url) {
        HttpURLConnection c = null;
        try {
            c = (HttpURLConnection) new URL(url).openConnection();
            c.setConnectTimeout(6000);
            c.setReadTimeout(8000);
            c.setRequestProperty("User-Agent", "Evernight/0.1");
            int code = c.getResponseCode();
            InputStream in = code >= 400 ? c.getErrorStream() : c.getInputStream();
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            if (in != null) {
                byte[] buf = new byte[4096];
                int n;
                while ((n = in.read(buf)) > 0)
                    out.write(buf, 0, n);
                in.close();
            }
            return code + "\n" + out.toString("UTF-8");
        } catch (Exception e) {
            return "0\n";
        } finally {
            if (c != null)
                c.disconnect();
        }
    }
}
