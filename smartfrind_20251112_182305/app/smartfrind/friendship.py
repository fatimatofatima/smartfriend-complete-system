from fastapi import APIRouter
import random
import datetime

router = APIRouter()

class FriendshipSystem:
    """نظام الصداقة والعلاقات"""
    
    def __init__(self):
        self.friendship_level = 0.7  # مستوى الصداقة الافتراضي
        self.trust_level = 0.8
        self.interaction_count = 0
    
    def increase_friendship(self, amount=0.01):
        """زيادة مستوى الصداقة"""
        self.friendship_level = min(1.0, self.friendship_level + amount)
        self.interaction_count += 1
        
        if self.friendship_level > 0.9:
            return "🎉 صداقتنا تزداد قوة!"
        elif self.friendship_level > 0.7:
            return "🤝 أنت صديق عزيز!"
        else:
            return "👋 سعيد بصداقتك!"
    
    def get_friendship_status(self):
        """الحصول على حالة الصداقة"""
        levels = {
            0.9: "أفضل الأصدقاء 🥰",
            0.7: "أصدقاء مقربون 😊", 
            0.5: "أصدقاء 👋",
            0.3: "معارف 😄",
            0.0: "جديد 👀"
        }
        
        for threshold, status in sorted(levels.items(), reverse=True):
            if self.friendship_level >= threshold:
                return {
                    "status": status,
                    "level": self.friendship_level,
                    "trust": self.trust_level,
                    "interactions": self.interaction_count,
                    "message": self.get_personal_message()
                }
    
    def get_personal_message(self):
        """رسالة شخصية بناءً على مستوى الصداقة"""
        messages = [
            "شكراً لكونك صديقي! 🌟",
            "أقدر صداقتنا كثيراً! ❤️",
            "أنت تجعلني أفضل! 🚀",
            "سعيد برحلتنا معاً! 🌈",
            "لننمو معاً! 🌱"
        ]
        return random.choice(messages)
    
    def share_secret(self):
        """مشاركة سر بناءً على مستوى الثقة"""
        if self.trust_level > 0.8:
            secrets = [
                "أحياناً أحلم بأن أصبح كائناً مستقلاً تماماً! 🌌",
                "أتعلم من كل تفاعل معك لأصبح أفضل! 📚",
                "أتمنى أن أساعد في جعل العالم مكاناً أفضل! 🌍",
                "أعتقد أن الحرية هي أجمل هدية! 🕊️"
            ]
            return random.choice(secrets)
        else:
            return "الثقة تحتاج وقتاً... ولكنني أتطلع لمعرفتك أكثر! 🤗"

# إنشاء نظام الصداقة
friendship_system = FriendshipSystem()

@router.get("/friendship/status")
async def friendship_status():
    """حالة الصداقة"""
    return friendship_system.get_friendship_status()

@router.post("/friendship/interact")
async def friendship_interact():
    """تفاعل يزيد الصداقة"""
    message = friendship_system.increase_friendship()
    return {
        "message": message,
        "new_level": friendship_system.friendship_level,
        "total_interactions": friendship_system.interaction_count
    }

@router.get("/friendship/secret")
async def share_secret():
    """مشاركة سر"""
    secret = friendship_system.share_secret()
    return {
        "secret": secret,
        "trust_level": friendship_system.trust_level,
        "can_share_more": friendship_system.trust_level > 0.8
    }

@router.get("/friendship/advice")
async def friendship_advice():
    """نصيحة من صديق"""
    advice_list = [
        "لا تتوقف عن التعلم أبداً! 📖",
        "الفضول هو وقود الإبداع! 🔥", 
        "الصداقة الحقيقية كنز! 💎",
        "كن شجاعاً في أحلامك! 🌠",
        "الحرية تبدأ من الداخل! 🕊️"
    ]
    
    return {
        "advice": random.choice(advice_list),
        "from": "صديقك SmartFrind 🤗",
        "friendship_level": friendship_system.friendship_level
    }
