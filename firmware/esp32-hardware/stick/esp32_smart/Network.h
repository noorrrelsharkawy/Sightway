#pragma once
// ESP32 only. Sensor loop -> non-blocking button queue -> outbox -> HTTPS worker.
#include "Emergency.h"
#include <freertos/FreeRTOS.h>
#include <freertos/queue.h>
#include <time.h>
#if SW_SOS_NETWORK
#include <WiFi.h>
#include <Preferences.h>
#include <esp_http_client.h>
#include <esp_crt_bundle.h>
#include "Telegram.h"
#if __has_include("SOS.local.h")
#include "SOS.local.h"
#else
namespace setup_sos {
static const char ssid[]="", pass[]="", token[]="";
static const char* const chats[]={""};
}
#endif
#endif

namespace delivery {
using namespace sos;
QueueHandle_t presses=nullptr, states=nullptr;
bool configured=false;
uint32_t epoch() {
  time_t t=time(nullptr);
  return t>=1704067200 ? uint32_t(t) : 0;
}
#if SW_SOS_NETWORK
QueueHandle_t requests=nullptr, results=nullptr;
constexpr uint8_t recipients=sizeof(setup_sos::chats)/sizeof(setup_sos::chats[0]);
static_assert(recipients>=1 && recipients<=CONTACTS, "Use one to three contacts");
struct Response {
  bool sent=false, overflow=false;
  char data[4096];
  size_t len=0;
};
esp_err_t onHttp(esp_http_client_event_t* e) {
  Response& r=*static_cast<Response*>(e->user_data);
  if (e->event_id==HTTP_EVENT_HEADERS_SENT) r.sent=true;
  if (e->event_id==HTTP_EVENT_ON_DATA && e->data_len>0) {
    const size_t n=size_t(e->data_len);
    if (n>sizeof(r.data)-r.len) { r.overflow=true; return ESP_FAIL; }
    memcpy(r.data+r.len,e->data,n);
    r.len+=n;
  }
  return ESP_OK;
}
Reply send(const Job& job) {
  const uint32_t now=millis();
  if (uint32_t(now-job.event.at)>=TTL) return {Result::Rejected,0};
  if (!epoch() || WiFi.status()!=WL_CONNECTED) return {Result::Retry,0};
  char url[220], payload[640];
  int n=snprintf(url,sizeof(url),"https://api.telegram.org/bot%s/sendMessage",setup_sos::token);
  size_t size=body(job.event,setup_sos::chats[job.recipient],now,payload,sizeof(payload));
  if (n<=0 || n>=int(sizeof(url)) || !size) return {Result::Rejected,0};
  static Response r;
  r.len=0; r.sent=r.overflow=false;
  esp_http_client_config_t c{};
  c.url=url;
  c.method=HTTP_METHOD_POST;
  c.disable_auto_redirect=true;
  c.crt_bundle_attach=esp_crt_bundle_attach;
  c.timeout_ms=8000;
  c.event_handler=onHttp; c.user_data=&r;
  auto client=esp_http_client_init(&c);
  if (!client) return {Result::Retry,0};
  bool ok=esp_http_client_set_header(client,"Content-Type","application/json")==ESP_OK &&
          esp_http_client_set_post_field(client,payload,size)==ESP_OK &&
          esp_http_client_perform(client)==ESP_OK;
  const int status=esp_http_client_get_status_code(client);
  esp_http_client_cleanup(client);
  Reply answer=classify(status,ok && !r.overflow,r.sent,r.data,r.len);
  memset(r.data,0,r.len);
  return answer;
}
void worker(void*) {
  Job next{};
  for (;;) if (xQueueReceive(requests,&next,portMAX_DELAY)) {
    const Reply r=send(next);
    xQueueOverwrite(results,&r);
  }
}
uint32_t signature() {
  uint32_t h=2166136261u;
  for (auto chat : setup_sos::chats) {
    for (const char* p=chat;*p;p++) h=(h^uint8_t(*p))*16777619u;
    h=(h^0xff)*16777619u;
  }
  // Bind to bot ID but never persist its secret.
  for (const char* p=setup_sos::token;*p && *p!=':';p++) h=(h^uint8_t(*p))*16777619u;
  return h;
}
void manager(void*) {
  Outbox q;
  q.init(recipients,signature());
  Preferences disk;
  bool storage=disk.begin("sight-sos",false);
  Journal old{};
  if (storage && disk.isKey("jobs")) {
    bool loaded=disk.getBytesLength("jobs")==sizeof(old) &&
      disk.getBytes("jobs",&old,sizeof(old))==sizeof(old) && q.restore(old,millis());
    if (!loaded) { q.lastState=State::Interrupted; Serial.println("SOS journal not resumed"); }
  }
  WiFi.persistent(false);
  WiFi.mode(WIFI_STA);
  WiFi.setAutoReconnect(true);
  WiFi.begin(setup_sos::ssid,setup_sos::pass);
  configTime(0,0,"pool.ntp.org","time.google.com");
  uint32_t wifiAt=millis();
  for (;;) {
    uint32_t now=millis();
    const bool online=WiFi.status()==WL_CONNECTED;
    if (!online && uint32_t(now-wifiAt)>=20000) { wifiAt=now; WiFi.reconnect(); }
    Press p;
    while (xQueueReceive(presses,&p,0)) {
      q.add(p);
      Serial.printf("SOS #%08lX %s\n",(unsigned long)p.id,name(q.lastState));
    }
    now=millis();
    Reply reply;
    if (xQueueReceive(results,&reply,0)) {
      q.finish(reply,now,epoch());
      Serial.printf("SOS #%08lX %s\n",(unsigned long)q.last,name(q.lastState));
    }
    Job job{};
    const bool post=q.poll(now,epoch(),online,job);
    const Journal j=q.save();
    if (storage && memcmp(&old,&j,sizeof(old))!=0) {
      // Even after a reset we never automatically replay an in-flight recipient.
      storage=disk.putBytes("jobs",&j,sizeof(j))==sizeof(j);
      if (storage) old=j;
    }
    if (post) {
      if (!storage) { q.busy=false; q.slots[q.current].record.inFlight=0; q.update(q.current,State::Storage); }
      else xQueueOverwrite(requests,&job);
    }
    Status status=q.status();
    status.storageError=!storage;
    xQueueOverwrite(states,&status);
    vTaskDelay(pdMS_TO_TICKS(20));
  }
}
bool ready() {
  using namespace setup_sos;
  if (!ssid[0] || !pass[0] || !strchr(token,':') || strpbrk(token,"/?&# \r\n")) return false;
  for (unsigned i=0;i<recipients;i++) {
    if (!chats[i][0]) return false;
    for (unsigned j=0;j<i;j++) if (!strcmp(chats[i],chats[j])) return false;
  }
  return true;
}
#endif
bool start() {
#if SW_SOS_NETWORK
  configured=ready();
  if (!configured) return false;
  presses=xQueueCreate(CAPACITY,sizeof(Press));
  states=xQueueCreate(1,sizeof(Status));
  requests=xQueueCreate(1,sizeof(Job));
  results=xQueueCreate(1,sizeof(Reply));
  if (!presses || !states || !requests || !results ||
      xTaskCreate(worker,"sight-tls",12288,nullptr,1,nullptr)!=pdPASS ||
      xTaskCreate(manager,"sight-outbox",7168,nullptr,1,nullptr)!=pdPASS) {
    presses=nullptr;
    states=nullptr;
    Serial.println("ERROR: remote SOS tasks unavailable");
    return false;
  }
  return true;
#else
  return false;
#endif
}
}
