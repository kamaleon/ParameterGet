#!/bin/bash

BUILD_DIR=bin
NAME=aws-env

targets=(
    "darwin/amd64"
    "darwin/arm64"
    "linux/386"
    "linux/amd64"
    "windows/386"
    "windows/amd64"
)

for target in "${targets[@]}"; do
    GOOS=${target%/*}
    GOARCH=${target#*/}
    CGO_ENABLED=0 GOOS=$GOOS GOARCH=$GOARCH go build -v -o $BUILD_DIR/$NAME-$GOOS-$GOARCH
done
