#!/bin/bash
cd /home/claude/w50/src
s=$1; o=/home/claude/build50/obj/$(echo $s | tr / _).o
g++ -std=c++17 -O1 -g -fPIC -w -c -I client-agent/https_client/include -I client-agent/https_client/src -I . -I shared_modules/utils -I shared_modules/common -I /usr/include/cjson -I shared/include -I /home/claude/jwtcpp/include $s -o $o 2>/home/claude/build50/err_$(echo $s|tr / _).txt && echo OK $s || echo FAIL $s
