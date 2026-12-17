#pragma once
#include <Arduino.h>
#include <WiFi.h>
#include <esp_camera.h>
#include <esp_https_server.h>
#include <atomic>
#include "Lifecycle.h"
#if __has_include("Camera.local.h")
#include "Camera.local.h"
#else
namespace setup_cam {
static const char ssid[]="", pass[]="", token[]="", certificate[]="", key[]="";
}
#endif

namespace cam {
constexpr bool FLIP_VERTICAL=false, MIRROR_HORIZONTAL=false;
httpd_handle_t web=nullptr, stream=nullptr;
std::atomic<bool> stopping{true}, fault{false};
std::atomic<unsigned> badFrames{0};
bool enabled=false;

bool authorize(httpd_req_t* req) {
  char value[72]{};
  const size_t n=httpd_req_get_hdr_value_len(req,"Authorization");
  bool ok=!stopping && n==sizeof(value)-1 &&
      httpd_req_get_hdr_value_str(req,"Authorization",value,sizeof(value))==ESP_OK &&
      bearer(value,n,setup_cam::token);
  httpd_resp_set_hdr(req,"Cache-Control","no-store");
  if (!ok) {
    httpd_resp_set_status(req,"401 Unauthorized");
    httpd_resp_sendstr(req,"Authentication required");
  }
  return ok;
}
struct Frame {
  camera_fb_t* fb;
  Frame():fb(esp_camera_fb_get()) {}
  Frame(const Frame&)=delete;
  ~Frame() { if (fb) esp_camera_fb_return(fb); }
  bool valid() const { return fb && fb->buf && fb->len && fb->format==PIXFORMAT_JPEG; }
};
bool checked(const Frame& f) {
  if (f.valid()) { badFrames=0; return true; }
  if (++badFrames>=3) fault=true;
  return false;
}
esp_err_t capture(httpd_req_t* req) {
  if (!authorize(req)) return ESP_FAIL;
  Frame f;
  if (!checked(f)) { httpd_resp_send_500(req); return ESP_FAIL; }
  httpd_resp_set_type(req,"image/jpeg");
  return httpd_resp_send(req,reinterpret_cast<const char*>(f.fb->buf),f.fb->len);
}
esp_err_t mjpeg(httpd_req_t* req) {
  if (!authorize(req)) return ESP_FAIL;
  if (httpd_resp_set_type(req,"multipart/x-mixed-replace; boundary=frame")!=ESP_OK) return ESP_FAIL;
  while (!stopping && !fault && WiFi.status()==WL_CONNECTED) {
    {
      Frame f;
      if (!checked(f) || stopping) return ESP_FAIL;
      char head[100];
      int size=snprintf(head,sizeof(head),"\r\n--frame\r\nContent-Type: image/jpeg\r\nContent-Length: %u\r\n\r\n",unsigned(f.fb->len));
      if (size<=0 || size>=int(sizeof(head)) ||
          httpd_resp_send_chunk(req,head,size)!=ESP_OK ||
          httpd_resp_send_chunk(req,reinterpret_cast<const char*>(f.fb->buf),f.fb->len)!=ESP_OK) return ESP_FAIL;
    }
    vTaskDelay(1);
  }
  return ESP_FAIL;
}
bool server(httpd_handle_t& handle,uint16_t port,uint16_t ctrl,const char* path,
            esp_err_t (*handler)(httpd_req_t*)) {
  httpd_ssl_config_t tls=HTTPD_SSL_CONFIG_DEFAULT();
  tls.httpd.ctrl_port=ctrl;
  tls.httpd.max_open_sockets=1;
  tls.httpd.recv_wait_timeout=3;
  tls.httpd.send_wait_timeout=3;
  tls.port_secure=port;
  tls.cacert_pem=reinterpret_cast<const uint8_t*>(setup_cam::certificate);
  tls.cacert_len=sizeof(setup_cam::certificate);
  tls.prvtkey_pem=reinterpret_cast<const uint8_t*>(setup_cam::key);
  tls.prvtkey_len=sizeof(setup_cam::key);
  httpd_uri_t route{};
  route.uri=path; route.method=HTTP_GET; route.handler=handler;
  if (httpd_ssl_start(&handle,&tls)!=ESP_OK) { handle=nullptr; return false; }
  return httpd_register_uri_handler(handle,&route)==ESP_OK;
}
class Device {
 public:
  uint32_t ip() const { return WiFi.status()==WL_CONNECTED ? uint32_t(WiFi.localIP()) : 0; }
  bool cameraFault() const { return fault; }
  void release() {
    esp_camera_deinit();
    fault=false; badFrames=0;
  }
  bool init() {
    const bool ps=psramFound();
    camera_config_t cfg{};
    cfg.ledc_channel=LEDC_CHANNEL_0; cfg.ledc_timer=LEDC_TIMER_0;
    cfg.pin_d0=5; cfg.pin_d1=18; cfg.pin_d2=19; cfg.pin_d3=21;
    cfg.pin_d4=36; cfg.pin_d5=39; cfg.pin_d6=34; cfg.pin_d7=35;
    cfg.pin_xclk=0; cfg.pin_pclk=22; cfg.pin_vsync=25; cfg.pin_href=23;
    cfg.pin_sccb_sda=26; cfg.pin_sccb_scl=27;
    cfg.pin_pwdn=32; cfg.pin_reset=-1;
    cfg.xclk_freq_hz=20000000; cfg.pixel_format=PIXFORMAT_JPEG;
    cfg.frame_size=FRAMESIZE_QVGA; cfg.jpeg_quality=15;
    cfg.fb_count=ps ? 2 : 1;
    cfg.grab_mode=ps ? CAMERA_GRAB_LATEST : CAMERA_GRAB_WHEN_EMPTY;
    cfg.fb_location=ps ? CAMERA_FB_IN_PSRAM : CAMERA_FB_IN_DRAM;
    esp_err_t rc=esp_camera_init(&cfg);
    if (rc!=ESP_OK) {
      Serial.printf("Camera init error 0x%x; waiting to retry\n",int(rc));
      return false;
    }
    sensor_t* s=esp_camera_sensor_get();
    if (!s || s->set_vflip(s,FLIP_VERTICAL)!=0 || s->set_hmirror(s,MIRROR_HORIZONTAL)!=0 ||
        s->set_brightness(s,1)!=0 || s->set_contrast(s,1)!=0 || s->set_saturation(s,0)!=0) {
      Serial.println("Sensor setup failed"); release(); return false;
    }
    bool good=false;
    { Frame test; good=test.valid(); }
    if (!good) { Serial.println("No JPEG at startup"); release(); return false; }
    Serial.printf("Local JPEG check OK; PSRAM=%d\n",int(ps));
    return true;
  }
  void connect() {
    if (enabled) WiFi.begin(setup_cam::ssid,setup_cam::pass);
  }
  void stop() {
    stopping=true;
    if (stream) { httpd_ssl_stop(stream); stream=nullptr; }
    if (web) { httpd_ssl_stop(web); web=nullptr; }
    Serial.println("Camera endpoints stopped");
  }
  bool start() {
    if (!enabled) return false;
    if (!server(web,443,32768,"/capture",capture) ||
        !server(stream,8443,32769,"/stream",mjpeg)) return false;
    stopping=false;
    Serial.printf("HTTPS handlers ready: %s 443/capture 8443/stream\n",WiFi.localIP().toString().c_str());
    return true;
  }
};
Device device;
Lifecycle life;
void begin() {
  Serial.begin(115200);
  enabled=setup_cam::ssid[0] && setup_cam::pass[0] && strlen(setup_cam::token)==64 &&
          setup_cam::certificate[0] && setup_cam::key[0];
  if (enabled) {
    WiFi.persistent(false); WiFi.mode(WIFI_STA);
    WiFi.setSleep(false); WiFi.setAutoReconnect(true);
  } else Serial.println("BENCH: local camera self-test only, network disabled");
}
void run() {
  life.step(device,millis());
  vTaskDelay(pdMS_TO_TICKS(50));
}
}
