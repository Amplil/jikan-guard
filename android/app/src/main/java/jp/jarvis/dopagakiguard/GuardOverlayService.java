package jp.jarvis.dopagakiguard;

import android.app.*;
import android.content.*;
import android.content.pm.*;
import android.graphics.Color;
import android.graphics.PixelFormat;
import android.media.AudioAttributes;
import android.media.AudioFocusRequest;
import android.media.AudioManager;
import android.os.*;
import android.provider.Settings;
import android.view.*;
import android.widget.*;
import java.util.*;
import java.util.concurrent.*;

/** Explicitly user-enabled foreground service; reads only local usage events. */
public final class GuardOverlayService extends Service {
 static final String ENABLED="blocking_enabled", STOP="jp.jarvis.dopagakiguard.STOP_BLOCKING";
 private static final String CHANNEL="active_guard";
 private static final int NOTIFICATION_ID=172;
 static volatile boolean running;
 private final Handler main=new Handler(Looper.getMainLooper());
 private final ExecutorService worker=Executors.newSingleThreadExecutor();
 private View overlay;
 private AudioManager audio;
 private AudioFocusRequest audioRequest;
 private AudioFocusGate audioGate;
 @Override public void onCreate(){
  super.onCreate();
  audio=getSystemService(AudioManager.class);
  audioRequest=new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
   .setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
   .setAcceptsDelayedFocusGain(false)
   .setOnAudioFocusChangeListener(change->{
    if(audioGate==null)return;
    if(change==AudioManager.AUDIOFOCUS_LOSS)audioGate.permanentLoss();
    else if(change==AudioManager.AUDIOFOCUS_GAIN)audioGate.gain();
   },main).build();
  audioGate=new AudioFocusGate(new AudioFocusGate.Port(){
   public boolean musicActive(){try{return audio!=null&&audio.isMusicActive();}catch(RuntimeException ignored){return false;}}
   public boolean acquire(){try{return audio!=null&&audio.requestAudioFocus(audioRequest)==AudioManager.AUDIOFOCUS_REQUEST_GRANTED;}catch(RuntimeException ignored){return false;}}
   public void release(){try{if(audio!=null)audio.abandonAudioFocusRequest(audioRequest);}catch(RuntimeException ignored){}}
  });
 }
 private boolean stopped,checking;
 private final Runnable poll=new Runnable(){public void run(){
  if(stopped)return;
  if(!Usage.prefs(GuardOverlayService.this).getBoolean(ENABLED,false)||!Usage.allowed(GuardOverlayService.this)||!Settings.canDrawOverlays(GuardOverlayService.this)){stopGuard();return;}
  if(!getSystemService(PowerManager.class).isInteractive()||getSystemService(KeyguardManager.class).isKeyguardLocked())hide();
  else if(!checking){
   checking=true;
   worker.submit(()->{
    Usage.Snapshot value=null;
    try{value=Usage.read(GuardOverlayService.this);}catch(RuntimeException ignored){}
    final Usage.Snapshot snapshot=value;
    main.post(()->{checking=false;if(stopped)return;applySnapshot(snapshot);});
   });
  }
  main.postDelayed(this,750);
 }};
 @Override public IBinder onBind(Intent intent){return null;}
 @Override public int onStartCommand(Intent intent,int flags,int id){
  if(intent!=null&&STOP.equals(intent.getAction())){stopGuard();return START_NOT_STICKY;}
  if(!Usage.prefs(this).getBoolean(ENABLED,false)||!Usage.allowed(this)||!Settings.canDrawOverlays(this)){stopGuard();return START_NOT_STICKY;}
  NotificationManager nm=getSystemService(NotificationManager.class);
  nm.createNotificationChannel(new NotificationChannel(CHANNEL,"利用制限",NotificationManager.IMPORTANCE_LOW));
  PendingIntent open=PendingIntent.getActivity(this,0,new Intent(this,MainActivity.class),PendingIntent.FLAG_IMMUTABLE|PendingIntent.FLAG_UPDATE_CURRENT);
  PendingIntent stop=PendingIntent.getService(this,1,new Intent(this,GuardOverlayService.class).setAction(STOP),PendingIntent.FLAG_IMMUTABLE|PendingIntent.FLAG_UPDATE_CURRENT);
  Notification n=new Notification.Builder(this,CHANNEL).setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
   .setContentTitle("ドパガキガード：制限中").setContentText("対象アプリの利用時間を端末内で確認しています")
   .setContentIntent(open).setOngoing(true).addAction(new Notification.Action.Builder(null,"停止",stop).build()).build();
  try{if(Build.VERSION.SDK_INT>=34)startForeground(NOTIFICATION_ID,n,ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE);
   else startForeground(NOTIFICATION_ID,n);
  }catch(RuntimeException e){stopGuard();return START_NOT_STICKY;}
  running=true;main.removeCallbacks(poll);main.post(poll);
  return START_STICKY;
 }
 private void applySnapshot(Usage.Snapshot snapshot){
  // Never remain in front of lock screen, OS permission settings, or the launcher.
  if(snapshot==null||!Settings.canDrawOverlays(this)||!Usage.allowed(this)||!Usage.prefs(this).getBoolean(ENABLED,false)
   ||!getSystemService(PowerManager.class).isInteractive()||getSystemService(KeyguardManager.class).isKeyguardLocked()){hide();return;}
  Set<String> exempt=new HashSet<>(Arrays.asList(getPackageName(),"android","com.android.settings","com.android.systemui","com.google.android.permissioncontroller","com.android.permissioncontroller"));
  Intent home=new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME);
  for(ResolveInfo info:getPackageManager().queryIntentActivities(home,0))exempt.add(info.activityInfo.packageName);
  long cap=Usage.prefs(this).getInt("minutes",30)*60000L;
  if(Budget.shouldBlock(snapshot.used,cap,snapshot.foreground,Usage.selected(this),exempt))show();else hide();
 }
 private void show(){
  if(overlay!=null){audioGate.update(true,SystemClock.elapsedRealtime());return;}
  LinearLayout screen=new LinearLayout(this);screen.setOrientation(LinearLayout.VERTICAL);screen.setGravity(Gravity.CENTER);
  screen.setBackgroundColor(Color.rgb(248,246,252));screen.setClickable(true);
  int pad=(int)(28*getResources().getDisplayMetrics().density);screen.setPadding(pad,pad,pad,pad);
  TextView title=new TextView(this);title.setText("今日の利用時間に達しました");title.setTextColor(Color.rgb(32,33,57));title.setTextSize(25);title.setGravity(Gravity.CENTER);screen.addView(title);
  TextView detail=new TextView(this);detail.setText("ドパガキガード｜ひと休みしましょう");detail.setTextColor(Color.rgb(32,33,57));detail.setTextSize(17);detail.setGravity(Gravity.CENTER);detail.setPadding(0,pad,0,pad);screen.addView(detail);
  Button home=new Button(this);home.setText("ホームに戻る");screen.addView(home);
  home.setOnClickListener(v->{try{startActivity(new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));}catch(RuntimeException ignored){}});
  WindowManager.LayoutParams params=new WindowManager.LayoutParams(WindowManager.LayoutParams.MATCH_PARENT,WindowManager.LayoutParams.MATCH_PARENT,
   WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,PixelFormat.OPAQUE);
  params.gravity=Gravity.TOP|Gravity.START;
  try{getSystemService(WindowManager.class).addView(screen,params);overlay=screen;audioGate.update(true,SystemClock.elapsedRealtime());}catch(RuntimeException ignored){overlay=null;audioGate.clear();}
 }
 private void hide(){if(audioGate!=null)audioGate.clear();if(overlay!=null){try{getSystemService(WindowManager.class).removeViewImmediate(overlay);}catch(RuntimeException ignored){}overlay=null;}}
 private void stopGuard(){stopped=true;running=false;Usage.prefs(this).edit().putBoolean(ENABLED,false).apply();main.removeCallbacks(poll);hide();stopForeground(STOP_FOREGROUND_REMOVE);stopSelf();}
 @Override public void onDestroy(){stopped=true;running=false;main.removeCallbacks(poll);hide();worker.shutdownNow();super.onDestroy();}
}