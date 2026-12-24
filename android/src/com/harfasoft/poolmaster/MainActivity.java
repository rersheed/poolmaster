package com.harfasoft.poolmaster;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.webkit.*;
import android.widget.*;

/** Shows the staff page as an app. The page itself lives on the website, so changes there need no new APK. */
public class MainActivity extends Activity {
  private static final String HOST = "rersheed.github.io", PATH = "/poolmaster/";
  private static final String START = "https://" + HOST + PATH + "staff.html";
  private WebView web;
  private LinearLayout offline;
  private boolean failed;

  @Override protected void onCreate(Bundle state) {
    super.onCreate(state);
    FrameLayout root = new FrameLayout(this);
    web = new WebView(this);
    WebSettings s = web.getSettings();
    s.setJavaScriptEnabled(true);
    s.setDomStorageEnabled(true); // keeps staff logged in
    s.setAllowFileAccess(false);
    s.setAllowContentAccess(false);
    web.setWebChromeClient(new WebChromeClient());
    web.setWebViewClient(new WebViewClient() {
      @Override public boolean shouldOverrideUrlLoading(WebView v, String url) {
        Uri u = Uri.parse(url);
        if ("https".equals(u.getScheme()) && HOST.equals(u.getHost()) && u.getPath() != null && u.getPath().startsWith(PATH)) return false;
        try { startActivity(new Intent(Intent.ACTION_VIEW, u)); } catch (Exception e) { /* nothing can open it */ }
        return true;
      }
      @Override public void onReceivedError(WebView v, WebResourceRequest r, WebResourceError e) { if (r.isForMainFrame()) fail(); }
      @Override public void onReceivedHttpError(WebView v, WebResourceRequest r, WebResourceResponse e) { if (r.isForMainFrame()) fail(); }
      @Override public void onPageFinished(WebView v, String url) { if (!failed) { web.setVisibility(View.VISIBLE); offline.setVisibility(View.GONE); } }
    });
    root.addView(web, new FrameLayout.LayoutParams(-1, -1));

    offline = new LinearLayout(this);
    offline.setOrientation(LinearLayout.VERTICAL);
    offline.setGravity(Gravity.CENTER);
    int pad = (int) (24 * getResources().getDisplayMetrics().density);
    offline.setPadding(pad, pad, pad, pad);
    TextView t = new TextView(this);
    t.setText(R.string.offline); t.setTextSize(20); t.setTextColor(0xffffffff); t.setGravity(Gravity.CENTER); t.setPadding(0, 0, 0, pad);
    Button b = new Button(this);
    b.setText(R.string.retry);
    b.setOnClickListener(new View.OnClickListener() { @Override public void onClick(View v) { load(); } });
    offline.addView(t);
    offline.addView(b, new LinearLayout.LayoutParams(-2, -2));
    offline.setVisibility(View.GONE);
    root.addView(offline, new FrameLayout.LayoutParams(-1, -1));
    setContentView(root);
    load();
  }

  private void load() { failed = false; web.loadUrl(START); }
  private void fail() { failed = true; web.setVisibility(View.INVISIBLE); offline.setVisibility(View.VISIBLE); }
  @Override protected void onResume() { super.onResume(); web.onResume(); if (failed) load(); }
  @Override protected void onPause() { web.onPause(); super.onPause(); }
  @Override protected void onStop() { CookieManager.getInstance().flush(); super.onStop(); }
  @Override protected void onDestroy() { ((FrameLayout) web.getParent()).removeView(web); web.destroy(); super.onDestroy(); }
}
