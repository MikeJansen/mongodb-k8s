#!/usr/bin/env bash

minikube start --memory=8192 --cpus=4
minikube addons enable ingress
minikube addons enable metrics-server

helm repo add mongodb https://mongodb.github.io/helm-charts
helm install kubernetes-operator mongodb/mongodb-kubernetes \
    --namespace mongodb \
    --create-namespace \
    --version 1.5.0 \
    --wait

helm repo add external-dns https://kubernetes-sigs.github.io/external-dns/
helm upgrade --install external-dns external-dns/external-dns --version 1.19.0 \
    --namespace external-dns \
    --create-namespace \
    --set provider=coredns \
    --set source=ingress \
#    --wait # not coming ready currently

helm upgrade --install \
  cert-manager oci://quay.io/jetstack/charts/cert-manager \
  --version v1.19.1 \
  --namespace cert-manager \
  --create-namespace \
  --set crds.enabled=true \
  --wait

helm upgrade --install trust-manager oci://quay.io/jetstack/charts/trust-manager \
  --install \
  --namespace cert-manager \
  --wait

helm upgrade --install ca-crt ./charts/ca-crt \
  --namespace cert-manager \
  --wait

helm upgrade --install mongodb-crt ./charts/mongodb-crt \
  --namespace mongodb \
  --wait

helm upgrade --install opsmanager ./charts/opsmanager \
  --namespace mongodb \
  --wait
