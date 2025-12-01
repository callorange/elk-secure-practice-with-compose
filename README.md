# 🔥 **최종 목표**

- Elasticsearch(보안 ON)
- Kibana(보안 ON, CA 사용)
- Logstash(보안 ON, CA 사용)
- TLS 인증서 직접 생성
- Logstash → Elasticsearch 인증 연결 OK
- 설정 파일 전부 host 마운트
- 메모리 최소화

---

# 📦 **1. 디렉토리 구조**

```
elk/
 ├─ docker-compose.yml
 ├─ certs/                 # TLS 인증서 저장
 ├─ elasticsearch/
 │    └─ elasticsearch.yml
 ├─ kibana/
 │    └─ kibana.yml
 └─ logstash/
      ├─ logstash.yml
      └─ pipeline/
            └─ logstash.conf
```

---

# 🐳 **2. docker-compose.yml (보안 ON)**

```yaml
version: "3.9"

services:

  elasticsearch:
    image: docker.elastic.co/elasticsearch/elasticsearch:8.19.7
    container_name: elasticsearch
    environment:
      - node.name=es01
      - cluster.name=es-cluster
      - discovery.type=single-node
      - http.host=0.0.0.0
      - xpack.security.enabled=true
      # ⚠️인증서 경로 주의 !!⚠️
      # HTTP SSL 설정
      - xpack.security.http.ssl.enabled=true
      - xpack.security.http.ssl.key=/usr/share/elasticsearch/config/certs/es01/es01.key
      - xpack.security.http.ssl.certificate=/usr/share/elasticsearch/config/certs/es01/es01.crt
      - xpack.security.http.ssl.certificate_authorities=/usr/share/elasticsearch/config/certs/ca/ca.crt
      # 클러스터 노드 간 SSL 설정
      - xpack.security.transport.ssl.enabled=true
      - xpack.security.transport.ssl.key=/usr/share/elasticsearch/config/certs/es01/es01.key
      - xpack.security.transport.ssl.certificate=/usr/share/elasticsearch/config/certs/es01/es01.crt
      - xpack.security.transport.ssl.certificate_authorities=/usr/share/elasticsearch/config/certs/ca/ca.crt
      - JAVA_OPTS=-Xms256m -Xmx256m
      - ELASTIC_PASSWORD=change_me  # ELASTIC_PASSWORD은 실제 운영에서는 안전하게 관리
    volumes:
      - ./elasticsearch/elasticsearch.yml:/usr/share/elasticsearch/config/elasticsearch.yml
      - ./certs:/usr/share/elasticsearch/config/certs
      - elasticsearch-data:/usr/share/elasticsearch/data
    ports:
      - "9200:9200"
    ulimits:
      memlock:
        soft: -1
        hard: -1

  kibana:
    image: docker.elastic.co/kibana/kibana:8.19.7
    container_name: kibana
    environment:
      - ELASTICSEARCH_HOSTS=https://elasticsearch:9200
      - ELASTICSEARCH_USERNAME=kibana_system
      - ELASTICSEARCH_PASSWORD=change_me  # 나중에 변경한 비밀번호 사용
      - SERVER_HOST=0.0.0.0
    depends_on:
      - elasticsearch
    ports:
      - "5601:5601"
    volumes:
      - ./kibana/kibana.yml:/usr/share/kibana/config/kibana.yml
      - ./certs:/usr/share/kibana/config/certs

  logstash:
    image: docker.elastic.co/logstash/logstash:8.19.7
    container_name: logstash
    environment:
      - http.host=0.0.0.0
      # 모니터링 설정
      - xpack.monitoring.enabled=true
      - xpack.monitoring.elasticsearch.hosts=["https://elasticsearch:9200"]
      - xpack.monitoring.elasticsearch.username=logstash_system
      - xpack.monitoring.elasticsearch.password=change_me
      # Logstash Output에서 사용 가능
      - ELASTICSEARCH_USERNAME=logstash_writer
      - ELASTICSEARCH_PASSWORD=change_me
      # JAVA 메모리
      - LS_JAVA_OPTS=-Xms256m -Xmx256m
    depends_on:
      - elasticsearch
    ports:
      - "5044:5044"  # beats input
      - "9600:9600"  # monitoring
    volumes:
      - ./logstash/logstash.yml:/usr/share/logstash/config/logstash.yml
      - ./logstash/pipeline:/usr/share/logstash/pipeline
      - ./certs:/usr/share/logstash/config/certs

  # filebeat:
  #   image: docker.elastic.co/beats/filebeat:8.19.7
  #   container_name: filebeat
  #   user: root
  #   volumes:
  #     - ./filebeat/filebeat.yml:/usr/share/filebeat/filebeat.yml
  #     - /var/log:/var/log  # 예시; 실제 로그 경로를 마운트
  #     - ./certs:/usr/share/filebeat/config/certs
  #   depends_on:
  #     - logstash

volumes:
  elasticsearch-data:
```

---

# 📝 **3. elasticsearch.yml**

```yaml
cluster.name: es-cluster
node.name: es01
network.host: 0.0.0.0
```

---

# 📝 **4. kibana.yml**

```yaml
server.host: "0.0.0.0"
elasticsearch.ssl.certificateAuthorities: /usr/share/kibana/config/certs/ca/ca.crt
```

---

# 📝 **5. logstash/logstash.yml**

```yaml
http.host: "0.0.0.0"
xpack.monitoring.enabled: true
xpack.monitoring.elasticsearch:
  ssl.certificate_authority: "/usr/share/logstash/config/certs/ca/ca.crt"
```

---

# 📝 **6. logstash/pipeline/logstash.conf (보안 연결 O)**

```
input {
  beats {
    port => 5044
    # 이 구간도 보안을 원한다면 ssl 설정을 추가해야 함
  }
}

output {
  elasticsearch {
    hosts => ["https://elasticsearch:9200"]
    index => "logstash-secure-%{+YYYY.MM.dd}"
    
    # 💡 환경 변수 참조로 비밀번호 하드코딩 제거 (보안 강화)
    user => "${ELASTICSEARCH_USERNAME}" 
    password => "${ELASTICSEARCH_PASSWORD}"
    
    ssl => true
    cacert => "/usr/share/logstash/config/certs/ca/ca.crt"
    
    # 💡 인증서 검증 활성화 (보안 필수)
    ssl_certificate_verification => false  # true 
  }
  stdout { codec => rubydebug }
}
```

---

# 🔐 **7. TLS 인증서 생성 및 계정 비밀번호 설정 절차 (ELK 필수 과정)**

### ✔ Step 1) CA 생성

```bash
docker run --rm \
  -v $(pwd)/certs:/certs \
  docker.elastic.co/elasticsearch/elasticsearch:8.19.7 \
  /usr/share/elasticsearch/bin/elasticsearch-certutil ca --pem --out /certs/elastic-stack-ca.zip
```

압축 풀기:

```bash
unzip certs/elastic-stack-ca.zip -d certs/
```

→ 여기서 `certs/ca/ca.crt`, `ca.key` 생김

### ✔ Step 2) ES용 인증서 생성

```bash
docker run --rm \
  -v $(pwd)/certs:/certs \
  docker.elastic.co/elasticsearch/elasticsearch:8.19.7 \
  /usr/share/elasticsearch/bin/elasticsearch-certutil cert \
    --ca-cert /certs/ca/ca.crt \
    --ca-key /certs/ca/ca.key \
    --name es01 \
		--dns elasticsearch \
		--dns localhost \
    --out /certs/es01.zip \
    --pem
```

압축 해제:

```bash
unzip certs/es01.zip -d certs
```

### ✔ Step 3) 계정 비밀번호 변경

```bash
docker compose up -d elasticsearch

docker exec -it elasticsearch /bin/bash

# elasticsearch-setup-passwords interactive 는 8.x 에서 deprecated 상태
elasticsearch-reset-password -u kibana_system -i --url "https://127.0.0.1:9200"
elasticsearch-reset-password -u logstash_system -i --url "https://127.0.0.1:9200"
```

### ✔ Step 4) Logstash에서 Output에 사용할 계정 생성

```bash
docker compose_up -d kibana
```

1. 키바나 접속
    1. Stack Menagement 
        1. Roles
            1. logstash_writer_role
                1. Cluster privileges: `manage_index_templates`, `monitor`
                2. Index privileges
                    1. Indices: `logstash-*`
                    2. privileges: `create_doc`, `view_index_metadata`, `create_index`
        2. Users
            1. logstash_writer 생성 및 비밀번호, Role 지정

---

# 🔥 **8. 컨테이너 실행**

```
docker compose up -d
```
