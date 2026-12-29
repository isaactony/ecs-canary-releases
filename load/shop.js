// Invented customers, ordering at a steady rate.
import http from "k6/http";
import { Counter } from "k6/metrics";

const failed = new Counter("orders_failed");
const slow = new Counter("orders_over_1s");
const products = ["tea", "bread", "charger", "shirt"];
const countries = ["KE", "KE", "KE", "UG", "UG", "TZ", "TZ", "RW"];
const pick = (list) => list[Math.floor(Math.random() * list.length)];

export const options = {
  // STRICT is for the test in GitHub. On AWS we want to count failures, not stop at them.
  thresholds: __ENV.STRICT ? { orders_failed: ["count==0"], http_reqs: ["count>200"] } : {},
  scenarios: {
    customers: {
      executor: "constant-arrival-rate",
      rate: Number(__ENV.RATE || 30),
      timeUnit: "1s",
      duration: __ENV.DURATION || "60s",
      preAllocatedVUs: 50,
      maxVUs: 200,
    },
  },
};

export default function () {
  const body = JSON.stringify({ product: pick(products), quantity: 1 + Math.floor(Math.random() * 3), country: pick(countries) });
  const answer = http.post(`${__ENV.URL}/orders`, body, { headers: { "Content-Type": "application/json" }, timeout: "10s" });
  if (answer.status !== 201) failed.add(1);
  if (answer.timings.duration > 1000) slow.add(1);
}
