#!/bin/bash

# --- 스크립트 설정 ---
ELASTIC_VERSION="8.19.7"  # Elasticsearch Docker 이미지 버전
ELASTIC_IMAGE="docker.elastic.co/elasticsearch/elasticsearch:$ELASTIC_VERSION"  # Docker 이미지 경로
CERTS_DIR="certs"  # 인증서 파일을 저장할 로컬 디렉터리 이름

# 1. 인증서 저장 디렉터리 생성
if [ ! -d "$CERTS_DIR" ]; then
    mkdir -p "$CERTS_DIR"
fi

# 2. Docker를 사용하여 CA 인증서 생성 및 로컬 볼륨에 저장
# -v $(pwd)/certs:/certs: 현재 디렉터리(/certs)를 컨테이너의 /certs에 마운트
# --rm: 컨테이너 실행 후 자동 삭제
docker run --rm \
    -v "$(pwd)/$CERTS_DIR:/certs" \
    "$ELASTIC_IMAGE" \
    /usr/share/elasticsearch/bin/elasticsearch-certutil ca --pem --out "/certs/elastic-stack-ca.zip"

# 3. 로컬에서 압축 해제 및 임시 파일 정리
ZIP_PATH="$CERTS_DIR/elastic-stack-ca.zip"
unzip "$ZIP_PATH" -d "$CERTS_DIR"  && rm "$ZIP_PATH"

# 4. Docker를 사용하여 es01 노드 인증서 생성 및 로컬 볼륨에 저장
# -v $(pwd)/certs:/certs: 현재 디렉터리(/certs)를 컨테이너의 /certs에 마운트
# --rm: 컨테이너 실행 후 자동 삭제
docker run --rm \
    -v "$(pwd)/$CERTS_DIR:/certs" \
    "$ELASTIC_IMAGE" \
    /usr/share/elasticsearch/bin/elasticsearch-certutil cert --ca-cert /certs/ca/ca.crt --ca-key /certs/ca/ca.key \
      --name es01 --dns es01 --dns elasticsearch --ip 127.0.0.1 --out /certs/es01.zip --pem

# 5. 로컬에서 압축 해제 및 임시 파일 정리
ZIP_PATH="$CERTS_DIR/es01.zip"
unzip "$ZIP_PATH" -d "$CERTS_DIR"  && rm "$ZIP_PATH"

