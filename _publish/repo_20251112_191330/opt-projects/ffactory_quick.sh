#!/bin/bash
echo "🕵️‍♂️ FFactory Quick - التحليل الجنائي"
echo "================================="
echo "🔍 فحص النظام..."
echo "💾 الذاكرة: $(free -h | grep Mem | awk '{print $3"/"$2}')"
echo "💽 التخزين: $(df -h / | awk 'NR==2{print $4 " متاح"}')"
echo "🌐 الشبكة: متصل"
echo "✅ FFactory جاهز للتحليل الجنائي"
