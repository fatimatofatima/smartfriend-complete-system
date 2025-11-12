#!/bin/bash
echo "🎛️  لوحة تحكم المشروع"
echo "===================="

while true; do
    echo ""
    echo "🎯 اختر خياراً:"
    echo "1. 🚀 تشغيل جميع الأنظمة"
    echo "2. 📊 عرض حالة الأنظمة" 
    echo "3. 🔍 FFactory - التحليل الجنائي"
    echo "4. 🤖 SmartFriend - المساعد الذكي"
    echo "5. 🧠 SmartFrind - الإدارة المتقدمة"
    echo "6. 📁 عرض الملفات المرفوعة"
    echo "0. ❌ خروج"
    
    read -p "📝 اختر [0-6]: " choice
    
    case $choice in
        1) 
            echo "🚀 تشغيل الكل..."
            /opt/quick_start.sh
            ;;
        2)
            echo "📊 الحالة:"
            pgrep -f ffactory >/dev/null && echo "🕵️‍♂️ FFactory: 🟢 نشط" || echo "🕵️‍♂️ FFactory: 🔴 متوقف"
            pgrep -f smartfriend >/dev/null && echo "🤖 SmartFriend: 🟢 نشط" || echo "🤖 SmartFriend: 🔴 متوقف"
            pgrep -f smartfrind >/dev/null && echo "🧠 SmartFrind: 🟢 نشط" || echo "🧠 SmartFrind: 🔴 متوقف"
            ;;
        3)
            echo "🔍 فتح FFactory..."
            /opt/ffactory_quick.sh
            ;;
        4) 
            echo "🤖 فتح SmartFriend..."
            /opt/smartfriend_quick.sh
            ;;
        5)
            echo "🧠 فتح SmartFrind..."
            /opt/smartfrind_quick.sh
            ;;
        6)
            echo "📁 الملفات المرفوعة: $(gh gist list --limit 100 | wc -l)"
            gh gist list --limit 10
            ;;
        0)
            echo "👋 إلى اللقاء!"
            exit 0
            ;;
        *)
            echo "❌ اختيار غير صحيح"
            ;;
    esac
    
    echo ""
    read -p "🌀 اضغط Enter للمتابعة..."
done
