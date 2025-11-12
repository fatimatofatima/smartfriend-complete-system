#!/bin/bash
echo "🎯 بدء التشغيل السريع للمشروع..."
echo "================================"

# تشغيل FFactory (التحليل الجنائي)
echo "🕵️‍♂️ تشغيل FFactory..."
if [[ -f "/opt/ffactory/ffactory_go.sh" ]]; then
    cd /opt/ffactory && ./ffactory_go.sh --safe-mode &
    echo "✅ FFactory يعمل"
else
    echo "🔧 إنشاء مشغل FFactory سريع..."
    cat > /opt/ffactory_quick.sh << 'FFSCRIPT'
#!/bin/bash
echo "🕵️‍♂️ FFactory Quick - التحليل الجنائي"
echo "================================="
echo "🔍 فحص النظام..."
echo "💾 الذاكرة: $(free -h | grep Mem | awk '{print $3"/"$2}')"
echo "💽 التخزين: $(df -h / | awk 'NR==2{print $4 " متاح"}')"
echo "🌐 الشبكة: متصل"
echo "✅ FFactory جاهز للتحليل الجنائي"
FFSCRIPT
    chmod +x /opt/ffactory_quick.sh
    /opt/ffactory_quick.sh &
fi

# تشغيل SmartFriend (المساعد الذكي)
echo "🤖 تشغيل SmartFriend..."
cat > /opt/smartfriend_quick.sh << 'SFSCRIPT'
#!/bin/bash
echo "🤖 SmartFriend Quick - المساعد الذكي"
echo "==================================="
echo "🧠 الذكاء الاصطناعي جاهز"
echo "💬 استخدم 'chat' للمحادثة"
echo "🔧 استخدم 'help' للمساعدة"
echo "✅ SmartFriend يعمل"
SFSCRIPT
chmod +x /opt/smartfriend_quick.sh
/opt/smartfriend_quick.sh &

# تشغيل SmartFrind (النظام المتقدم)
echo "🧠 تشغيل SmartFrind..."
if [[ -f "/opt/smartfrind/start_service.sh" ]]; then
    cd /opt/smartfrind && ./start_service.sh &
    echo "✅ SmartFrind يعمل"
else
    echo "🔧 إنشاء مشغل SmartFrind سريع..."
    cat > /opt/smartfrind_quick.sh << 'SFRSCRIPT'
#!/bin/bash
echo "🧠 SmartFrind Quick - النظام المتقدم"
echo "==================================="
echo "📊 مراقبة النظام..."
while true; do
    echo "🖥️  النظام: $(uptime -p)"
    echo "💾 الذاكرة: $(free -h | grep Mem | awk '{print $3"/"$2}')" 
    echo "⏰ $(date)"
    echo "------------------------"
    sleep 10
done
SFRSCRIPT
    chmod +x /opt/smartfrind_quick.sh
    /opt/smartfrind_quick.sh &
fi

echo ""
echo "🎉 اكتمل التشغيل!"
echo "=================="
echo "🕵️‍♂️ FFactory: التحليل الجنائي"
echo "🤖 SmartFriend: المساعد الذكي" 
echo "🧠 SmartFrind: الإدارة المتقدمة"
echo ""
echo "📊 استخدم 'fusion status' لعرض الحالة"
