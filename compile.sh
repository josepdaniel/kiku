#!/bin/bash


last=$(stat -c %Y ./case.md)

while true; do
  cur=$(stat -c %Y ./case.md)
  if [ $cur != $last ]; then
    docker run --rm -u $(id -u):$(id -g) -v $(pwd):/data minlag/mermaid-cli -i /data/sequence.md -o /data/sequence.svg
    pandoc case.md -o case.html
  fi
  last=$cur
  sleep 2
done
