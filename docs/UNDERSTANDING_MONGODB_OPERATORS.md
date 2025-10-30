# MongoDB Kubernetes Operators - TLS Configuration Guide

## Overview

This repository contains MongoDB Kubernetes Operators that manage MongoDB deployments and Ops Manager instances. This guide focuses on understanding the APIs, controllers, and TLS configuration.

## Key Custom Resources

### 1. MongoDB Resource (`MongoDB`)
**Location**: `/workspaces/mongodb-kubernetes/api/v1/mdb/mongodb_types.go`

The `MongoDB` resource supports three deployment types:
- **Standalone**: Single MongoDB instance
- **ReplicaSet**: MongoDB Replica Set
- **ShardedCluster**: MongoDB Sharded Cluster with mongos, config servers, and shards

#### Key Fields:
```go
type MongoDB struct {
    metav1.TypeMeta
    metav1.ObjectMeta
    Status MongoDbStatus
    Spec   MongoDbSpec
}

type MongoDbSpec struct {
    DbCommonSpec                           // Common configuration
    ShardedClusterSpec                     // For sharded clusters
    Members int                            // Number of replica set members
    PodSpec *MongoDbPodSpec               // Pod-level configuration
    MemberConfig []MemberOptions          // Per-member configuration (votes, priorities, tags)
}
```

### 2. MongoDBOpsManager Resource (`MongoDBOpsManager`)
**Location**: `/workspaces/mongodb-kubernetes/api/v1/om/opsmanager_types.go`

Manages Ops Manager deployment within Kubernetes.

#### Key Fields:
```go
type MongoDBOpsManager struct {
    metav1.TypeMeta
    metav1.ObjectMeta
    Spec   MongoDBOpsManagerSpec
    Status MongoDBOpsManagerStatus
}

type MongoDBOpsManagerSpec struct {
    Version      string                        // Ops Manager version
    Replicas     int                           // Number of Ops Manager instances
    AppDB        AppDBSpec                     // Application database configuration
    Backup       *MongoDBOpsManagerBackup     // Backup daemon configuration
    Security     *MongoDBOpsManagerSecurity   // TLS/Security settings
    Configuration map[string]string            // Ops Manager configuration properties
}
```

## TLS/Security Configuration

### Understanding the Security Structure

#### MongoDB Resource Security
**Location**: `/workspaces/mongodb-kubernetes/api/v1/mdb/mongodb_types.go` (line 748)

```go
type Security struct {
    TLSConfig      *TLSConfig      // TLS configuration
    Authentication *Authentication // Authentication settings
    Roles          []MongoDBRole   // Database roles
    RoleRefs       []MongoDBRoleRef
    CertificatesSecretsPrefix string // Prefix for certificate secret names
}

type TLSConfig struct {
    Enabled bool                     // DEPRECATED: Use certsSecretPrefix instead
    AdditionalCertificateDomains []string // Additional domains for certificate
    CA string                        // ConfigMap containing CA certificate (ca.pem)
}
```

#### Key Methods for TLS:
```go
// Check if TLS is enabled
func (s *Security) IsTLSEnabled() bool

// Get member certificate secret name
func (s *Security) MemberCertificateSecretName(defaultName string) string

// Get agent client certificate secret name
func (s Security) AgentClientCertificateSecretName(resourceName string) string

// Get internal cluster auth secret name
func (s Security) InternalClusterAuthSecretName(defaultName string) string
```

#### MongoDBOpsManager Security
**Location**: `/workspaces/mongodb-kubernetes/api/v1/om/opsmanager_types.go` (line 267)

```go
type MongoDBOpsManagerSecurity struct {
    TLS MongoDBOpsManagerTLS
    CertificatesSecretsPrefix string
}

type MongoDBOpsManagerTLS struct {
    SecretRef TLSSecretRef  // Reference to TLS secret
    CA        string        // CA ConfigMap name
}

type TLSSecretRef struct {
    Name string  // Name of the secret containing TLS certificates
}
```

### TLS Certificate Management

#### Certificate Controller
**Location**: `/workspaces/mongodb-kubernetes/controllers/operator/certs/`

Key files:
- `certificates.go`: Main certificate validation and creation logic
- `cert_configurations.go`: Configuration builders for different deployment types

#### Certificate Flow:

1. **Secret Validation**: The operator expects secrets of type `kubernetes.io/tls` with:
   - `tls.crt`: Certificate
   - `tls.key`: Private key

2. **PEM Secret Creation**: The operator creates a `-pem` suffixed secret containing the concatenation of certificate and key.

3. **Certificate Verification**: Validates certificates contain proper DNS names for all pods in the StatefulSet.

#### Key Functions:

```go
// Verify and create PEM secret from kubernetes.io/tls secret
func VerifyAndEnsureCertificatesForStatefulSet(
    ctx context.Context, 
    secretReadClient, secretWriteClient secrets.SecretClient, 
    secretName string, 
    opts Options, 
    log *zap.SugaredLogger
) error

// Validate certificate contains required DNS names
func validatePemData(data []byte, additionalDomains []string) error
```

### Configuring TLS for MongoDB

#### Step 1: Create Certificate Secret

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: my-mongodb-cert
  namespace: mongodb
type: kubernetes.io/tls
data:
  tls.crt: <base64-encoded-certificate>
  tls.key: <base64-encoded-private-key>
```

#### Step 2: Create CA ConfigMap (Optional but recommended)

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: my-mongodb-ca
  namespace: mongodb
data:
  ca.pem: |
    -----BEGIN CERTIFICATE-----
    <CA certificate content>
    -----END CERTIFICATE-----
```

#### Step 3: Configure MongoDB Resource with TLS

```yaml
apiVersion: mongodb.com/v1
kind: MongoDB
metadata:
  name: my-replica-set
  namespace: mongodb
spec:
  type: ReplicaSet
  version: "7.0.0"
  members: 3
  credentials: my-credentials
  opsManager:
    configMapRef:
      name: my-project
  
  # TLS Configuration
  security:
    # Method 1: Using certsSecretPrefix (Recommended)
    certsSecretPrefix: my-mongodb
    
    # The operator will look for secrets named:
    # - my-mongodb-my-replica-set-cert (member certificates)
    # - my-mongodb-my-replica-set-clusterfile (internal cluster auth)
    
    tls:
      ca: my-mongodb-ca  # Optional: CA ConfigMap for validation
      additionalCertificateDomains:
        - "*.example.com"
        - "custom.domain.com"
    
    # Authentication configuration
    authentication:
      enabled: true
      modes:
        - SCRAM
      # For X.509 authentication:
      # modes:
      #   - X509
      # agents:
      #   mode: X509
```

#### Certificate DNS Names Required:

The certificate must include DNS names for all pods:
- `<pod-name>.<service-name>.<namespace>.svc.<cluster-domain>`
- Example: `my-replica-set-0.my-replica-set-svc.mongodb.svc.cluster.local`

For a 3-member replica set named `my-replica-set`:
- `my-replica-set-0.my-replica-set-svc.mongodb.svc.cluster.local`
- `my-replica-set-1.my-replica-set-svc.mongodb.svc.cluster.local`
- `my-replica-set-2.my-replica-set-svc.mongodb.svc.cluster.local`

### Configuring TLS for Ops Manager

#### Step 1: Create Certificate Secret

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: ops-manager-tls
  namespace: mongodb
type: kubernetes.io/tls
data:
  tls.crt: <base64-encoded-certificate>
  tls.key: <base64-encoded-private-key>
```

#### Step 2: Configure MongoDBOpsManager with TLS

```yaml
apiVersion: mongodb.com/v1
kind: MongoDBOpsManager
metadata:
  name: ops-manager
  namespace: mongodb
spec:
  version: "7.0.0"
  replicas: 3
  adminCredentials: ops-manager-admin
  
  # TLS Configuration for Ops Manager
  security:
    certsSecretPrefix: ops-manager
    tls:
      secretRef:
        name: ops-manager-tls
      ca: ops-manager-ca
  
  # Application Database Configuration
  applicationDatabase:
    members: 3
    version: "7.0.0"
    
    # AppDB also needs TLS configuration
    security:
      certsSecretPrefix: ops-manager-appdb
      tls:
        ca: ops-manager-appdb-ca
    
    # AppDB needs credentials to connect to Ops Manager
    opsManager:
      configMapRef:
        name: ops-manager-project
```

### Using cert-manager

If using cert-manager for certificate generation:

```yaml
# Certificate for MongoDB
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: my-mongodb-cert
  namespace: mongodb
spec:
  secretName: my-mongodb-cert
  issuerRef:
    name: my-issuer
    kind: ClusterIssuer
  dnsNames:
    - "my-replica-set-0.my-replica-set-svc.mongodb.svc.cluster.local"
    - "my-replica-set-1.my-replica-set-svc.mongodb.svc.cluster.local"
    - "my-replica-set-2.my-replica-set-svc.mongodb.svc.cluster.local"
    - "*.my-replica-set-svc.mongodb.svc.cluster.local"
```

## Controller Architecture

### MongoDB Controllers

#### ReplicaSet Controller
**Location**: `/workspaces/mongodb-kubernetes/controllers/operator/mongodbreplicaset_controller.go`

**Reconciliation Flow**:
1. Fetch and validate the MongoDB resource
2. Read project configuration and credentials from ConfigMap/Secret
3. Connect to Ops Manager API
4. Ensure certificates are valid (if TLS enabled)
5. Create/update StatefulSet with proper configuration
6. Configure agents (monitoring and backup)
7. Update automation config in Ops Manager
8. Monitor deployment status and update MongoDB resource status

**Key Method**: `Reconcile(ctx context.Context, request reconcile.Request)`

#### Sharded Cluster Controller
**Location**: `/workspaces/mongodb-kubernetes/controllers/operator/mongodbshardedcluster_controller.go`

Similar to ReplicaSet but manages:
- Config server StatefulSet
- Multiple shard StatefulSets
- Mongos Deployment

#### Standalone Controller
**Location**: `/workspaces/mongodb-kubernetes/controllers/operator/mongodbstandalone_controller.go`

Simplified version for single-instance deployments.

### Ops Manager Controller
**Location**: `/workspaces/mongodb-kubernetes/controllers/operator/mongodbopsmanager_controller.go`

**Reconciliation Flow**:
1. Validate Ops Manager resource
2. Ensure AppDB (application database) is created and healthy
3. Create Ops Manager StatefulSet
4. Initialize Ops Manager (create first admin user)
5. Configure backup daemon (if enabled)
6. Set up TLS certificates for Ops Manager and AppDB
7. Update status

**Key Components**:
- `OpsManagerReconciler`: Main reconciler
- `OpsManagerReconcilerHelper`: Per-reconciliation state management

## Code Locations for Deep Dives

### API Definitions
- MongoDB API: `/workspaces/mongodb-kubernetes/api/v1/mdb/`
- Ops Manager API: `/workspaces/mongodb-kubernetes/api/v1/om/`
- Status types: `/workspaces/mongodb-kubernetes/api/v1/status/`

### Controllers
- Main controllers: `/workspaces/mongodb-kubernetes/controllers/operator/`
- Certificate management: `/workspaces/mongodb-kubernetes/controllers/operator/certs/`
- Agent configuration: `/workspaces/mongodb-kubernetes/controllers/operator/agents/`
- Authentication: `/workspaces/mongodb-kubernetes/controllers/operator/authentication/`

### Ops Manager Integration
- OM API client: `/workspaces/mongodb-kubernetes/controllers/om/`
- Automation config: `/workspaces/mongodb-kubernetes/controllers/om/automation_config.go`
- Backup configuration: `/workspaces/mongodb-kubernetes/controllers/om/backup/`

### StatefulSet Construction
- StatefulSet builders: `/workspaces/mongodb-kubernetes/controllers/operator/construct/`
- Pod spec builders: `/workspaces/mongodb-kubernetes/api/v1/mdb/podspecbuilder.go`

### Helper Utilities
- DNS utilities: `/workspaces/mongodb-kubernetes/pkg/dns/`
- PEM file handling: `/workspaces/mongodb-kubernetes/controllers/operator/pem/`
- Multi-cluster support: `/workspaces/mongodb-kubernetes/pkg/multicluster/`

## Troubleshooting TLS Issues

### Common Issues

1. **Certificate validation failures**
   - Check that certificate contains all required DNS names
   - Verify certificate is not expired
   - Ensure CA certificate is properly referenced

2. **Agent connection issues**
   - Verify agent certificates are in correct format (PEM)
   - Check that `-pem` secrets are created by operator
   - Review agent logs for certificate errors

3. **Ops Manager to AppDB TLS issues**
   - Ensure AppDB has TLS configured with proper certificates
   - Verify Ops Manager CA ConfigMap is correctly specified
   - Check project ConfigMap for SSL settings

### Debugging Commands

```bash
# Check certificate secret
kubectl get secret my-mongodb-cert -n mongodb -o yaml

# Check generated PEM secret
kubectl get secret my-mongodb-cert-pem -n mongodb -o yaml

# View operator logs
kubectl logs -n mongodb-operator deployment/mongodb-kubernetes-operator

# Check MongoDB resource status
kubectl get mongodb my-replica-set -n mongodb -o yaml

# View pod logs
kubectl logs -n mongodb my-replica-set-0 -c mongodb-agent
```

## Security Best Practices

1. **Use cert-manager**: Automate certificate lifecycle management
2. **Rotate certificates**: Operator supports certificate rotation via `-pem` secrets with previous certificates
3. **Enable X.509 authentication**: For highest security, use X.509 for both client and internal cluster auth
4. **Separate certificates**: Use different certificates for Ops Manager and AppDB
5. **CA certificates**: Always specify CA certificates for validation

## Advanced Topics

### Multi-Cluster TLS Configuration
**Location**: `/workspaces/mongodb-kubernetes/pkg/multicluster/`

For multi-cluster deployments, each cluster needs its own certificate secrets but can share CA.

### Custom Certificate Domains
Use `additionalCertificateDomains` for external access scenarios:

```yaml
security:
  tls:
    additionalCertificateDomains:
      - "mongodb.example.com"
      - "*.mongodb.example.com"
```

### Horizontal Scaling with TLS
When scaling up:
- Ensure certificates include DNS names for new pods
- Operator will validate before allowing scale-up

When scaling down:
- Existing certificates remain valid
- No certificate changes required

## Summary

The MongoDB Kubernetes Operators provide comprehensive TLS support through:

1. **Declarative API**: Specify TLS settings in resource specs
2. **Automatic validation**: Operator validates certificates before deployment
3. **PEM secret generation**: Converts `kubernetes.io/tls` secrets to agent-compatible format
4. **Ops Manager integration**: Configures Ops Manager with proper TLS settings
5. **Certificate rotation**: Supports smooth certificate updates without downtime

For the most reliable TLS setup:
- Use `certsSecretPrefix` instead of deprecated `enabled: true`
- Provide `kubernetes.io/tls` type secrets
- Specify CA ConfigMaps for validation
- Include all required DNS names in certificates
- Test certificate validity before applying to production
