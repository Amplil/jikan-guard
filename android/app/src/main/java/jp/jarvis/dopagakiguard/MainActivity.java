package jp.jarvis.dopagakiguard;
import android.app.*;
import android.content.*;
import android.content.pm.*;
import android.graphics.Color;
import android.os.*;
import android.net.Uri;
import android.provider.Settings;
import android.text.InputType;
import android.view.*;
import android.widget.*;
import java.util.*;
import java.util.concurrent.*;
public final class MainActivity extends Activity {
 private TextView status,permissions,blockingStatus; private EditText minutes; private LinearLayout apps, usageSetup;
 private HomeBanner homeBanner;
 private final ExecutorService worker=Executors.newSingleThreadExecutor();private int revision=0;
 private final Handler handler=new Handler(Looper.getMainLooper());
 private final Runnable refresh=new Runnable(){public void run(){update();handler.postDelayed(this,10000);}};
 private int dp(int x){return (int)(x*getResources().getDisplayMetrics().density);}
 private TextView label(String s,int size){TextView t=new TextView(this);t.setText(s);t.setTextSize(size);t.setTextColor(Color.rgb(32,33,57));t.setPadding(0,dp(8),0,dp(8));return t;}
 private void button(LinearLayout box,String title,Runnable action){Button b=new Button(this);b.setText(title);box.addView(b);b.setOnClickListener(v->action.run());}
 @Override public void onCreate(Bundle b){super.onCreate(b);
  LinearLayout screen=new LinearLayout(this);screen.setOrientation(LinearLayout.VERTICAL);screen.setBackgroundColor(Color.rgb(246,244,251));
  ScrollView scroll=new ScrollView(this);LinearLayout box=new LinearLayout(this);box.setOrientation(LinearLayout.VERTICAL);box.setPadding(dp(24),dp(20),dp(24),dp(32));scroll.addView(box);
  screen.addView(scroll,new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT,0,1));
  LinearLayout bannerFooter=new LinearLayout(this);bannerFooter.setOrientation(LinearLayout.VERTICAL);bannerFooter.setVisibility(View.GONE);screen.addView(bannerFooter);
  setContentView(screen);
  screen.setOnApplyWindowInsetsListener((v,insets)->{android.graphics.Insets i=insets.getInsets(WindowInsets.Type.systemBars()|WindowInsets.Type.ime());v.setPadding(i.left,i.top,i.right,i.bottom);return insets;});
  TextView tagline=label("ドパガキに待ったを",12);tagline.setTextColor(Color.rgb(101,101,123));tagline.setPadding(0,0,0,0);box.addView(tagline);
  TextView title=label("ドパガキガード",26);title.setPadding(0,0,0,dp(8));box.addView(title);
  status=label(Usage.allowed(this)?"確認中…":"利用時間の計測をはじめる",24);box.addView(status);
  box.addView(label("選んだアプリを合計して、毎日0時に区切ります。動画だけでなく、アプリが手前にある時間の推定です。",15));
  box.addView(label("制限時間に達すると対象アプリの画面を覆い、対応する動画・音楽の音声を止めます。Androidの仕様により停止できないアプリや、利用時間に誤差が生じる場合があります。",15));
  permissions=label("",14);box.addView(permissions);
  blockingStatus=label("",15);box.addView(blockingStatus);
  button(box,"画面を覆う権限の設定",this::openOverlaySettings);
  button(box,"利用制限を開始",this::startBlocking);
  button(box,"利用制限を停止",this::stopBlocking);
  usageSetup=new LinearLayout(this);usageSetup.setOrientation(LinearLayout.VERTICAL);box.addView(usageSetup);
  usageSetup.addView(label("使い始めるには",19));
  usageSetup.addView(label("選んだアプリを何分使ったか、端末内だけで集計します。使用状況データは外部に送信しません。",15));
  usageSetup.addView(label("設定画面で「ドパガキガード」を選び、「使用状況へのアクセスを許可」をオンにして、このアプリに戻ってください。項目名は端末により異なります。",15));
  button(usageSetup,"Androidの使用状況設定を開く",this::openUsageSettings);
  button(usageSetup,"「アクセスを拒否されました」と出るとき",this::showUsageHelp);
  usageSetup.addView(label("許可はあとでも設定できます。許可しなくても、対象アプリや時間の目安は保存できます。",14));
  usageSetup.setVisibility(Usage.allowed(this)?View.GONE:View.VISIBLE);
  homeBanner=new HomeBanner(this,box,bannerFooter);
  box.addView(label("1日の共通の目安（分）",18));minutes=new EditText(this);minutes.setInputType(InputType.TYPE_CLASS_NUMBER);minutes.setText(""+Usage.prefs(this).getInt("minutes",30));minutes.setContentDescription("1日合計の目安、1分から1440分");box.addView(minutes);
  button(box,"目安を保存",()->{try{int m=Integer.parseInt(minutes.getText().toString());if(m<1||m>1440)throw new NumberFormatException();Usage.prefs(this).edit().putInt("minutes",m).apply();update();Toast.makeText(this,"保存しました",Toast.LENGTH_SHORT).show();}catch(NumberFormatException e){minutes.setError("1〜1440分を入力してください");}});
  Switch notify=new Switch(this);notify.setText("目安に達したら通知する");notify.setChecked(Usage.prefs(this).getBoolean("notify",false));box.addView(notify);
  box.addView(label("通知は約15分以上の間隔で確認し、OSにより遅延・停止します。リアルタイムではありません。再起動後はこのアプリを開くと再開。1日1回まで。",14));
  notify.setOnCheckedChangeListener((v,on)->{Usage.prefs(this).edit().putBoolean("notify",on).apply();if(on&&Build.VERSION.SDK_INT>=33&&checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED)requestPermissions(new String[]{android.Manifest.permission.POST_NOTIFICATIONS},11);int result=CheckJob.schedule(this);if(result!=android.app.job.JobScheduler.RESULT_SUCCESS)Toast.makeText(this,"定期確認を登録できませんでした。アプリ内の確認は使えます",Toast.LENGTH_LONG).show();update();});
  button(box,"今すぐ確認",this::update);button(box,"通知のシステム設定",()->startActivity(new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE,getPackageName())));
  box.addView(label("合計するアプリ",20));apps=new LinearLayout(this);apps.setOrientation(LinearLayout.VERTICAL);box.addView(apps);loadApps();
  button(box,"選択をすべて解除",()->{Usage.prefs(this).edit().putStringSet("selected",new HashSet<>()).apply();loadApps();update();});
  box.addView(label(BuildConfig.ADS_ENABLED
   ?"設定と選択は端末内のみ。利用履歴そのものは保存せず、Androidの履歴から計算します。利用時間・対象アプリ・生年月日を広告サービスへ渡すことはありません。広告と同意の確認ではGoogleのサービスが通信します。"
   :"設定と選択は端末内のみ。通信・広告・アカウントはありません。利用履歴そのものは保存せず、Androidの履歴から計算します。",14));
 }
 private void openOverlaySettings(){
  new AlertDialog.Builder(this).setTitle("利用制限のための画面表示")
   .setMessage("選んだアプリの利用時間が上限に達したとき、ドパガキガードがその画面を覆います。使用中のアプリ名と利用時間は端末内のみで処理し、画面の内容は読み取りません。制限を停止したりAndroid設定で権限を解除できます。")
   .setNegativeButton("キャンセル",null).setPositiveButton("同意して設定を開く",(d,n)->{
    if(!openSettings(new Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION,Uri.fromParts("package",getPackageName(),null))))
     Toast.makeText(this,"Android設定の「他のアプリの上に表示」を開いてください",Toast.LENGTH_LONG).show();
   }).show();
 }
 private void startBlocking(){
  if(!Usage.allowed(this)){openUsageSettings();return;}
  if(!Settings.canDrawOverlays(this)){openOverlaySettings();return;}
  if(Usage.selected(this).isEmpty()){Toast.makeText(this,"対象アプリを選択してください",Toast.LENGTH_SHORT).show();return;}
  Usage.prefs(this).edit().putBoolean(GuardOverlayService.ENABLED,true).apply();
  try{startForegroundService(new Intent(this,GuardOverlayService.class));}
  catch(RuntimeException e){Usage.prefs(this).edit().putBoolean(GuardOverlayService.ENABLED,false).apply();Toast.makeText(this,"制限を開始できませんでした",Toast.LENGTH_LONG).show();}
  handler.postDelayed(this::update,800);
 }
 private void stopBlocking(){
  Usage.prefs(this).edit().putBoolean(GuardOverlayService.ENABLED,false).apply();
  stopService(new Intent(this,GuardOverlayService.class));update();
 }
 private boolean openSettings(Intent intent){
  try{startActivity(intent);return true;}
  catch(ActivityNotFoundException|SecurityException e){return false;}
 }
 private void openUsageSettings(){
  if(!openSettings(new Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS))){
   new AlertDialog.Builder(this).setTitle("使用状況の設定を開けませんでした")
    .setMessage("Androidの「設定」で「使用状況へのアクセス」または「アプリの使用状況データ」を検索してください。")
    .setPositiveButton("閉じる",null).setNeutralButton("Androidの設定",(d,n)->{
     if(!openSettings(new Intent(Settings.ACTION_SETTINGS)))Toast.makeText(this,"ホーム画面から「設定」を開いてください",Toast.LENGTH_LONG).show();
    }).show();
  }
 }
 private void showUsageHelp(){
  new AlertDialog.Builder(this).setTitle("Androidにアクセスを拒否されたとき")
   .setMessage("Androidが使用状況データへのアクセスを制限していると、計測は始まりません。\n\n"
    +"まずGoogle Playから入れた版か確認してください。以前の試用APKが入っている場合は、設定が消えることがあるので、すぐに削除せず、目安と選択したアプリを控えてください。\n\n"
    +"ご自身の端末で、提供元を確認して許可する場合だけ、「アプリ情報」→右上の「︙」→「制限付き設定を許可」を確認してください。この項目がある場合は、案内に従った後、使用状況の設定に戻ります。\n\n項目がない場合や会社・保護者が管理する端末では、無理に変更せず、端末名・Androidのバージョンと表示された文言を確認してください。")
   .setNegativeButton("閉じる",null)
   .setNeutralButton("アプリ情報",(d,n)->{
    if(!openSettings(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,Uri.fromParts("package",getPackageName(),null))))
     Toast.makeText(this,"Androidの設定でドパガキガードのアプリ情報を開いてください",Toast.LENGTH_LONG).show();
   })
   .setPositiveButton("Android公式ヘルプ",(d,n)->{
    if(!openSettings(new Intent(Intent.ACTION_VIEW,Uri.parse("https://support.google.com/android/answer/12623953?hl=ja"))))
     Toast.makeText(this,"ブラウザで「Android 制限付き設定について」を検索してください",Toast.LENGTH_LONG).show();
   }).show();
 }
 private void loadApps(){apps.removeAllViews();Set<String> selected=Usage.selected(this);Intent intent=new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER);
  List<ResolveInfo> list=getPackageManager().queryIntentActivities(intent,0);list.sort(Comparator.comparing(r->r.loadLabel(getPackageManager()).toString()));Set<String> seen=new HashSet<>();
  for(ResolveInfo r:list){String pkg=r.activityInfo.packageName;if(pkg.equals(getPackageName())||!seen.add(pkg))continue;CheckBox cb=new CheckBox(this);cb.setText(r.loadLabel(getPackageManager())+"\n"+pkg);cb.setChecked(selected.contains(pkg));apps.addView(cb);cb.setOnCheckedChangeListener((v,on)->{Set<String> s=Usage.selected(this);if(on)s.add(pkg);else s.remove(pkg);Usage.prefs(this).edit().putStringSet("selected",s).apply();update();});}
  if(seen.isEmpty())apps.addView(label("選択できるアプリがありません",16));
 }
 private void update(){
  int version=++revision;boolean granted=Usage.allowed(this);
  blockingStatus.setText("画面遮断: "+(GuardOverlayService.running?"有効":(Settings.canDrawOverlays(this)?"停止中（開始ボタンで有効にする）":"権限未設定")));
  usageSetup.setVisibility(granted?View.GONE:View.VISIBLE);
  permissions.setText("利用状況: "+(granted?"許可あり":"設定待ち（未計測）")+"　通知: "+(CheckJob.notificationsAllowed(this)?"許可あり":"未許可 / 無効"));
  if(!granted){status.setText("利用時間の計測をはじめる");return;}
  worker.submit(()->{Usage.Snapshot s=null;try{s=Usage.read(this);}catch(SecurityException ignored){}final Usage.Snapshot data=s;runOnUiThread(()->{if(isDestroyed()||version!=revision)return;
   if(!Usage.allowed(this)){usageSetup.setVisibility(View.VISIBLE);permissions.setText("利用状況: 設定待ち（未計測）　通知: "+(CheckJob.notificationsAllowed(this)?"許可あり":"未許可 / 無効"));status.setText("利用時間の計測をはじめる");return;}
   if(data==null){status.setText("未計測：利用データを読み取れません。端末のロックを解除してから「今すぐ確認」をお試しください。");return;}
   if(Usage.selected(this).isEmpty()){status.setText("まず対象アプリを選択");return;}
   long cap=Usage.prefs(this).getInt("minutes",30)*60000L,remaining=Budget.remaining(data.used,cap);
   status.setText(data.day+"\n今日の合計 "+(data.used/60000)+"分 "+((data.used/1000)%60)+"秒\n"+(remaining==0?"目安に達しました。ひと休みしましょう":"あと "+((remaining+59999)/60000)+"分（目安）"));CheckJob.check(this,data);
  });});
 }
 @Override protected void onResume(){super.onResume();CheckJob.schedule(this);handler.post(refresh);if(homeBanner!=null)homeBanner.onResume();}
 @Override protected void onPause(){if(homeBanner!=null)homeBanner.onPause();handler.removeCallbacks(refresh);super.onPause();}
 @Override protected void onDestroy(){if(homeBanner!=null)homeBanner.onDestroy();handler.removeCallbacks(refresh);worker.shutdownNow();super.onDestroy();}
}
