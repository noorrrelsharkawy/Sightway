#pragma once
#include <stdint.h>
#include <math.h>
#include <stdio.h>

namespace sos {
constexpr uint8_t CONTACTS = 3, CAPACITY = 4;
constexpr uint32_t TTL = 120000, MAX_FIX_AGE = 10000;
enum class State : uint8_t {
  Idle, Local, Pending, Accepted, Failed, Uncertain, Expired, Full, Interrupted, Storage
};
inline const char* name(State s) {
  switch (s) {
    case State::Local: return "LOCAL_ONLY";
    case State::Pending: return "PENDING";
    case State::Accepted: return "API_ACCEPTED";
    case State::Failed: return "FAILED";
    case State::Uncertain: return "UNCONFIRMED";
    case State::Expired: return "EXPIRED";
    case State::Full: return "QUEUE_FULL";
    case State::Interrupted: return "INTERRUPTED";
    case State::Storage: return "STORAGE_ERROR";
    default: return "IDLE";
  }
}
struct Fix {
  double lat, lon;
  uint32_t age;
  bool valid;
  bool fresh() const {
    return valid && age <= MAX_FIX_AGE && isfinite(lat) && isfinite(lon)
        && lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180;
  }
};
struct Press { uint32_t id, at, epoch; Fix fix; };
struct Status { uint32_t id; State state; uint8_t pending, accepted; bool storageError; };
enum class Result : uint8_t { Accepted, Retry, Rejected, Ambiguous };
struct Reply { Result result; uint32_t afterMs; };
struct Job { Press event; uint8_t recipient; };

// No coordinates, keys or contact addresses in the persistent journal.
// Each bit corresponds to one recipient in the same provisioned contact set.
struct Record {
  uint32_t id, epoch;
  uint32_t retryEpoch[CONTACTS];
  uint8_t accepted, failed, uncertain, inFlight;
  uint8_t tries[CONTACTS];
  State state;
};
struct Journal {
  uint32_t schema, contacts;
  Record entries[CAPACITY];
};
struct Slot {
  Record record{};
  uint32_t at = 0, retryAt[CONTACTS]{}, backoff[CONTACTS]{};
  Fix fix{};
  bool restoring = false;
};
class Outbox {
 public:
  Slot slots[CAPACITY]{};
  uint8_t all = 0;
  uint32_t group = 0;
  bool busy = false;
  uint8_t current = 0, contact = 0, cursor = 0;
  uint32_t last = 0;
  State lastState = State::Idle;

  void init(uint8_t count, uint32_t signature) {
    all = count && count <= CONTACTS ? uint8_t((1u << count)-1) : 0;
    group = signature;
  }
  Status status() const {
    Status s{last,lastState,0,0,false};
    for (const auto& slot : slots) {
      if (slot.record.state == State::Pending) ++s.pending;
      if (slot.record.id == last) s.accepted = slot.record.accepted;
    }
    return s;
  }
  void update(uint8_t i, State state) {
    Record& r=slots[i].record;
    r.state=state;
    last=r.id;
    lastState=state;
  }
  bool add(const Press& p) {
    last=p.id;
    if (!all) { lastState=State::Local; return false; }
    for (uint8_t i=0;i<CAPACITY;++i) {
      if (slots[i].record.state==State::Pending) continue;
      Slot& s=slots[i];
      s=Slot{};
      s.record.id=p.id; s.record.epoch=p.epoch; s.at=p.at;
      if (p.fix.fresh()) s.fix=p.fix;
      update(i,State::Pending);
      return true;
    }
    lastState=State::Full;
    return false;
  }
  Journal save() const {
    Journal j{0x53570302u,group,{}};
    for (uint8_t i=0;i<CAPACITY;i++) j.entries[i]=slots[i].record;
    return j;
  }
  void settle(uint8_t i) {
    const Record& r=slots[i].record;
    if ((r.accepted|r.failed|r.uncertain)!=all) update(i,State::Pending);
    else update(i, r.uncertain ? State::Uncertain : r.failed ? State::Failed : State::Accepted);
  }
  bool restore(const Journal& j,uint32_t now) {
    if (j.schema!=0x53570302u || j.contacts!=group || !all) return false;
    for (uint8_t i=0;i<CAPACITY;i++) {
      Slot& slot=slots[i];
      slot=Slot{};
      slot.record=j.entries[i];
      Record& r=slot.record;
      if (r.state!=State::Pending) continue;
      r.uncertain |= r.inFlight; // reset during a POST: never replay that recipient
      r.inFlight=0;
      settle(i);
      if (r.state!=State::Pending) continue;
      if (!r.epoch) { update(i,State::Interrupted); continue; }
      slot.at=now;
      slot.restoring=true; // require trusted time before resuming
    }
    return true;
  }
  // Single writer. Save journal before handing a Job to the network task.
  bool poll(uint32_t now,uint32_t epoch,bool online,Job& out) {
    for (uint8_t k=0;k<CAPACITY;++k) {
      const uint8_t i=(cursor+k)%CAPACITY;
      Slot& s=slots[i];
      Record& r=s.record;
      if (r.state!=State::Pending || r.inFlight) continue;
      if (s.restoring && epoch) {
        if (epoch < r.epoch || epoch-r.epoch >= TTL/1000) { update(i,State::Expired); continue; }
        s.at=now-(epoch-r.epoch)*1000u;
        for (uint8_t n=0;n<CONTACTS;n++) {
          if (r.retryEpoch[n]>epoch) {
            const uint32_t left=r.retryEpoch[n]-epoch;
            s.retryAt[n]=now;
            s.backoff[n]=left>=TTL/1000 ? TTL : left*1000;
          }
        }
        s.restoring=false;
      }
      if (uint32_t(now-s.at)>=TTL) { update(i,State::Expired); continue; }
      if (s.restoring || busy || !online || !epoch) continue;
      for (uint8_t n=0;n<CONTACTS && (all & (1u<<n));n++) {
        const uint8_t bit=uint8_t(1u<<n);
        if ((r.accepted|r.uncertain|r.failed)&bit) continue;
        if (uint32_t(now-s.retryAt[n]) < s.backoff[n]) continue;
        ++r.tries[n];
        r.inFlight=bit;
        current=i; contact=n; cursor=(i+1)%CAPACITY; busy=true;
        out=Job{Press{r.id,s.at,r.epoch,s.fix},n};
        return true;
      }
    }
    return false;
  }
  void finish(Reply reply,uint32_t now,uint32_t epoch=0) {
    if (!busy) return;
    busy=false;
    Slot& s=slots[current];
    Record& r=s.record;
    const uint8_t bit=r.inFlight;
    r.inFlight=0;
    if (reply.result==Result::Accepted) r.accepted|=bit;
    else if (reply.result==Result::Ambiguous) r.uncertain|=bit;
    else if (reply.result==Result::Rejected || r.tries[contact]>=3) r.failed|=bit;
    else {
      s.retryAt[contact]=now;
      const uint32_t wait=5000u*r.tries[contact];
      s.backoff[contact]=reply.afterMs > wait ? reply.afterMs : wait;
      // After a reboot respect both the recorded API wait and the overall TTL.
      r.retryEpoch[contact]=epoch ? epoch+(s.backoff[contact]+999)/1000+1 : 0;
    }
    settle(current);
  }
};
}
