#pragma once
#include "Emergency.h"
#include <ArduinoJson.h>
#include <string.h>
namespace sos {
inline size_t body(const Press& p,const char* recipient,uint32_t now,char* dst,size_t len) {
  JsonDocument doc;
  char location[190], text[420];
  if (p.fix.fresh()) {
    snprintf(location,sizeof(location),
             "موقع وقت الضغطة، عمر القراءة وقتها %lu ms\nhttps://maps.google.com/?q=%.6f,%.6f",
             (unsigned long)p.fix.age,p.fix.lat,p.fix.lon);
  } else snprintf(location,sizeof(location),"الموقع غير متاح");
  const int n=snprintf(text,sizeof(text),
        "طلب استغاثة من العصاية #%08lX\nمنذ %lu ثانية وقت محاولة الإرسال\n%s",
        (unsigned long)p.id,(unsigned long)(uint32_t(now-p.at)/1000),location);
  if (n<=0 || size_t(n)>=sizeof(text)) return 0;
  doc["chat_id"]=recipient;
  doc["text"]=text;
  if (doc.overflowed() || measureJson(doc)>=len) return 0;
  return serializeJson(doc,dst,len);
}
// No automatic repeat after a POST with an ambiguous response. It may already
// have been accepted. HTTP status by itself never proves delivery.
inline Reply classify(int code, bool complete,bool transmitted,char* data,size_t length) {
  if (!transmitted) return {Result::Retry,0};
  if (!complete || !length) return {Result::Ambiguous,0};
  JsonDocument doc;
  if (deserializeJson(doc,data,length) || !doc["ok"].is<bool>()) return {Result::Ambiguous,0};
  if (doc["ok"].as<bool>()) {
    if (code==200 && doc["result"]["message_id"].is<int>() &&
        doc["result"]["message_id"].as<int>()>0) return {Result::Accepted,0};
    return {Result::Ambiguous,0};
  }
  if (code==429) {
    uint32_t seconds=doc["parameters"]["retry_after"] | 5u;
    return {Result::Retry,seconds>=TTL/1000 ? TTL : seconds*1000u};
  }
  if (code>=500) return {Result::Retry,0};
  return {Result::Rejected,0};
}
}
