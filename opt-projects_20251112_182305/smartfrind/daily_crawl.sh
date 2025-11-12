#!/bin/bash
echo "$(date): بدء الزحف اليومي" >> /var/log/smartfrind-crawl.log
curl -X POST "http://127.0.0.1:8210/spider/crawl?max_pages=10"
echo "$(date): اكتمل الزحف" >> /var/log/smartfrind-crawl.log
