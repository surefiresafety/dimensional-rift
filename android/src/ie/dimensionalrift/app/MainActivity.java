package ie.dimensionalrift.app;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.net.wifi.WifiManager;
import android.os.Bundle;
import android.view.View;
import android.view.WindowManager;
import android.webkit.JavascriptInterface;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import org.json.JSONObject;

/** The game, full screen, from files inside the app. It never opens a web page. */
public final class MainActivity extends Activity {
  private static final String HOST = "rift.local", HOME = "https://" + HOST + "/index.html";
  private WebView web; private Relay relay; private WifiManager.MulticastLock lock;

  @Override protected void onCreate(Bundle state) {
    super.onCreate(state);
    getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
    WifiManager wifi = (WifiManager) getApplicationContext().getSystemService(Context.WIFI_SERVICE);
    if (wifi != null) { lock = wifi.createMulticastLock("rift"); lock.setReferenceCounted(false); }
    relay = new Relay(this::tell);
    open();
  }

  private void open() {
    web = new WebView(this); web.setBackgroundColor(0xFF0C0A18);
    WebSettings s = web.getSettings();
    s.setJavaScriptEnabled(true); s.setDomStorageEnabled(true); s.setMediaPlaybackRequiresUserGesture(false);
    s.setAllowFileAccess(false); s.setAllowContentAccess(false); s.setSupportZoom(false); s.setTextZoom(100);
    web.setWebChromeClient(new WebChromeClient());
    web.setWebViewClient(new WebViewClient() {
      @Override public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest q) { return serve(q.getUrl()); }
      @Override public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest q) { return !HOST.equals(q.getUrl().getHost()); }
      @Override public boolean onRenderProcessGone(WebView v, RenderProcessGoneDetail d) { relay.leave(); v.destroy(); web = null; recreate(); return true; }
    });
    web.addJavascriptInterface(new Lan(), "RiftLan");
    setContentView(web); web.loadUrl(HOME);
  }

  private WebResourceResponse serve(Uri u) {
    String path = u.getPath() == null ? "" : u.getPath().substring(Math.min(1, u.getPath().length()));
    if (HOST.equals(u.getHost()) && path.matches("[a-z0-9/_-]+\\.(html|woff2)")) {
      try { return new WebResourceResponse(path.endsWith("html") ? "text/html" : "font/woff2", path.endsWith("html") ? "utf-8" : null, getAssets().open(path)); } catch (IOException e) { /* not one of ours */ }
    }
    WebResourceResponse none = new WebResourceResponse("text/plain", "utf-8", new ByteArrayInputStream(new byte[0])); none.setStatusCodeAndReasonPhrase(404, "Not Found"); return none;
  }

  private void tell(String kind, String a, String b) {
    String js = "window.__lan&&__lan(" + JSONObject.quote(kind) + "," + JSONObject.quote(a) + "," + JSONObject.quote(b) + ")";
    runOnUiThread(() -> { if (web != null) web.evaluateJavascript(js, null); });
  }

  /** What the game may ask of the app. */
  final class Lan {
    private void hold(boolean on) { if (lock != null) { if (on) lock.acquire(); else if (lock.isHeld()) lock.release(); } }
    @JavascriptInterface public void host(String name) { hold(true); relay.host(name); }
    @JavascriptInterface public void join(String at) { relay.join(at); }
    @JavascriptInterface public void find() { hold(true); relay.find(); }
    @JavascriptInterface public void send(String body) { relay.send(body); }
    /** Hands the room code to whichever app the player chooses. */
    @JavascriptInterface public void share(String text) {
      String t = text == null ? "" : text.substring(0, Math.min(200, text.length()));
      runOnUiThread(() -> startActivity(Intent.createChooser(new Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, t), null)));
    }
    @JavascriptInterface public void leave() { hold(false); relay.leave(); }
  }

  @Override public void onWindowFocusChanged(boolean on) {
    super.onWindowFocusChanged(on);
    if (on) getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_LAYOUT_STABLE | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION);
  }
  @Override protected void onPause() { super.onPause(); if (web != null) web.onPause(); }
  @Override protected void onResume() { super.onResume(); if (web != null) web.onResume(); }
  @Override protected void onDestroy() { relay.leave(); if (lock != null && lock.isHeld()) lock.release(); if (web != null) { web.destroy(); web = null; } super.onDestroy(); }

  /** Back goes to the menu first; from the menu it leaves the game. */
  @Override public void onBackPressed() {
    if (web == null) { finish(); return; }
    web.evaluateJavascript("(function(){try{return window.__riftBack()}catch(e){return false}})()", r -> { if (!"true".equals(r)) moveTaskToBack(true); });
  }
}
