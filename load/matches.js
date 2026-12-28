import http from "k6/http";
import { check, sleep } from "k6";

const URL = __ENV.URL || "http://localhost:8080";

export const options = {
  stages: [
    { duration: "15s", target: 10 },
    { duration: "35s", target: 10 },
    { duration: "10s", target: 0 },
  ],
  thresholds: {
    http_req_failed: ["rate<0.01"],
    http_req_duration: ["p(95)<500"],
  },
};

export default function () {
  for (const path of ["/matches", "/stats"]) {
    const res = http.get(`${URL}${path}`);
    check(res, { "status is 200": (r) => r.status === 200 });
  }
  sleep(0.1);
}
