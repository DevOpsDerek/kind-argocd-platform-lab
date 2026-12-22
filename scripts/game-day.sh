#!/usr/bin/env bash
# Rehearses two failures against the running lab and times what happens.
#
#   1. Someone changes the live service by hand. Argo CD should undo it.
#   2. Someone scales the service to zero. Nothing undoes that, so an alert must
#      catch it, and the runbook must fix it.
#
# Usage: ./scripts/game-day.sh   (after ./scripts/lab.sh create)
set -euo pipefail

context="kind-${KIND_CLUSTER_NAME:-argocd-lab}"
namespace=golden-path-demo
service=secure-service
report="${GAME_DAY_REPORT:-/dev/null}"

k() { kubectl --context "${context}" "$@"; }

# wait_for <seconds> <command...>: prints how long it took, or fails.
wait_for() {
  local limit="$1" start="${SECONDS}"
  shift
  until "$@" >/dev/null 2>&1; do
    if ((SECONDS - start >= limit)); then
      echo "Gave up after ${limit}s waiting for: $*" >&2
      return 1
    fi
    sleep 1
  done
  echo $((SECONDS - start))
}

prometheus="$(k -n observability get service -l app=kube-prometheus-stack-prometheus -o jsonpath='{.items[0].metadata.name}')"
query() {
  local encoded
  encoded="$(jq -rn --arg q "$1" '$q | @uri')"
  k get --raw "/api/v1/namespaces/observability/services/${prometheus}:9090/proxy/api/v1/query?query=${encoded}" | jq -r '.data.result | length'
}
scraped() { [[ "$(query "up{namespace=\"${namespace}\",service=\"${service}\"} == 1")" -ge 2 ]]; }
alerting() { [[ "$(query "ALERTS{alertname=\"ServiceDown\",alertstate=\"firing\",service=\"${service}\"}")" -ge 1 ]]; }
quiet() { [[ "$(query "ALERTS{alertname=\"ServiceDown\",service=\"${service}\"}")" -eq 0 ]]; }
image_is() { [[ "$(k -n "${namespace}" get deployment "${service}" -o jsonpath='{.spec.template.spec.containers[0].image}')" == "$1" ]]; }
ready_is() { [[ "$(k -n "${namespace}" get deployment "${service}" -o jsonpath='{.status.readyReplicas}')" -ge "$1" ]]; }
gone() { [[ -z "$(k -n "${namespace}" get pods -l app.kubernetes.io/instance="${service}" -o name)" ]]; }

echo "== Before: healthy, monitored and quiet"
wait_for 300 ready_is 2 >/dev/null
wait_for 300 scraped >/dev/null
wait_for 180 quiet >/dev/null

echo "== Drill 1: change the live image by hand"
original="$(k -n "${namespace}" get deployment "${service}" -o jsonpath='{.spec.template.spec.containers[0].image}')"
k -n "${namespace}" set image "deployment/${service}" "${service}=ghcr.io/stefanprodan/podinfo:does-not-exist" >/dev/null
reverted="$(wait_for 300 image_is "${original}")"
echo "Argo CD put it back after ${reverted}s"
ready_is 2 && echo "Two healthy pods kept serving throughout"
k -n "${namespace}" rollout status "deployment/${service}" --timeout=180s >/dev/null

echo "== Drill 2: scale to zero"
k -n "${namespace}" scale "deployment/${service}" --replicas=0 >/dev/null
down="${SECONDS}"
wait_for 120 gone >/dev/null
detected="$(wait_for 600 alerting)"
detected=$((SECONDS - down))
echo "ServiceDown fired ${detected}s after the change"
state="$(k -n argocd get application "${service}" -o jsonpath='{.status.sync.status}')"
replicas="$(k -n "${namespace}" get deployment "${service}" -o jsonpath='{.spec.replicas}')"
echo "By then Argo CD said '${state}', with ${replicas} replicas requested"
[[ "${replicas}" == 0 ]] || { echo "Something restored the service by itself, so the runbook is out of date" >&2; exit 1; }

echo "== Fix it with the runbook"
k -n "${namespace}" scale "deployment/${service}" --replicas=2 >/dev/null
restored="$(wait_for 180 ready_is 2)"
echo "Service healthy ${restored}s after the fix"
cleared="$(wait_for 300 quiet)"
cleared=$((cleared + restored))
echo "Alert cleared ${cleared}s after the fix"

{
  echo "### Game day results"
  echo
  echo "| Measure | Time |"
  echo "| --- | --- |"
  echo "| Argo CD undid a manual change | ${reverted}s |"
  echo "| Alert fired after scaling to zero | ${detected}s |"
  echo "| Service healthy after following the runbook | ${restored}s |"
  echo "| Alert cleared after the fix | ${cleared}s |"
} | tee -a "${report}"
