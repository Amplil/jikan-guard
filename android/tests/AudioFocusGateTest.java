import jp.jarvis.dopagakiguard.AudioFocusGate;
public final class AudioFocusGateTest {
 static final class Fake implements AudioFocusGate.Port {boolean active,allow;int gets,releases;public boolean musicActive(){return active;}public boolean acquire(){gets++;return allow;}public void release(){releases++;}}
 static void eq(int expected,int actual){if(expected!=actual)throw new AssertionError(expected+" != "+actual);}
 public static void main(String[] args){
  Fake p=new Fake();AudioFocusGate g=new AudioFocusGate(p);p.allow=true;p.active=true;
  g.update(false,0);eq(0,p.gets);g.update(true,1);eq(1,p.gets);g.update(true,2001);eq(1,p.gets);
  g.permanentLoss();g.update(true,2002);eq(2,p.gets);g.update(true,5000);eq(2,p.gets);
  g.update(false,5001);eq(1,p.releases);g.update(false,5002);eq(1,p.releases);g.gain();
  p.active=false;g.update(true,5003);eq(2,p.gets);p.active=true;p.allow=false;g.update(true,5004);eq(3,p.gets);g.update(true,6000);eq(3,p.gets);g.update(true,7004);eq(4,p.gets);
  g.clear();eq(2,p.releases);g.update(false,9000);eq(4,p.gets);eq(2,p.releases);
  System.out.println("PASS no focus before overlay, no unnecessary repeat, loss retry, silent skip, failed retry, exact release and stale callback isolation");
 }
}
