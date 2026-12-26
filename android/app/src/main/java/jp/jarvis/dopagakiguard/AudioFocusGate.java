package jp.jarvis.dopagakiguard;

/** Own the audio focus only while the visible usage-limit screen owns the foreground.
 * Injectable port keeps the timing and cleanup behavior testable without Android. */
public final class AudioFocusGate {
 public interface Port { boolean musicActive(); boolean acquire(); void release(); }
 private final Port port;
 private boolean blocked, requested, held;
 private long lastAttempt=Long.MIN_VALUE;
 private static final long RETRY_MS=2000L;
 public AudioFocusGate(Port port){this.port=port;}
 public void update(boolean visible,long now){
  if(!visible){clear();return;}
  blocked=true;
  if(held||!port.musicActive()||lastAttempt!=Long.MIN_VALUE&&now-lastAttempt<RETRY_MS)return;
  lastAttempt=now;requested=true;
  held=port.acquire();
 }
 /** A transient loss (for example a call) leaves the request on the focus stack. */
 public void permanentLoss(){if(blocked){held=false;}}
 public void gain(){if(blocked&&requested)held=true;}
 public void clear(){
  blocked=false;held=false;lastAttempt=Long.MIN_VALUE;
  if(requested){requested=false;port.release();}
 }
}
