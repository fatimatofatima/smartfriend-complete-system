import json, re, time
from datetime import datetime

class BehavioralAnalyzer:
    def analyze_behavior(self, text: str, user_id: str = None):
        # تحليل سلوكي بسيط
        analysis = {
            "timestamp": datetime.now().isoformat(),
            "text_length": len(text),
            "word_count": len(text.split()),
            "contains_question": "?" in text,
            "contains_emotion": any(emoji in text for emoji in ["❤", "😊", "😢", "😠"]),
            "language": "arabic" if any(char in text for char in "ء-ي") else "other",
            "complexity": "high" if len(text.split()) > 10 else "low",
            "sentiment": self.analyze_sentiment(text)
        }
        
        return {
            "engine": "behavioral_analyzer",
            "analysis": analysis,
            "user_id": user_id,
            "confidence": 0.85
        }
    
    def analyze_sentiment(self, text: str):
        positive_words = ["حب", "سعيد", "جميل", "رائع", "شكرا", "ممتاز"]
        negative_words = ["غاضب", "حزين", "سيء", "مشكلة", "خطأ"]
        
        text_lower = text.lower()
        positive = sum(1 for word in positive_words if word in text_lower)
        negative = sum(1 for word in negative_words if word in text_lower)
        
        if positive > negative:
            return "positive"
        elif negative > positive:
            return "negative"
        else:
            return "neutral"

class ForensicAnalyzer:
    def analyze_forensic(self, case_data: dict):
        return {
            "engine": "forensic_analyzer",
            "case_id": case_data.get("case_id", "unknown"),
            "analysis": {
                "data_patterns": self.detect_patterns(case_data),
                "risk_level": self.assess_risk(case_data),
                "recommendations": self.generate_recommendations(case_data)
            },
            "timestamp": datetime.now().isoformat()
        }
    
    def detect_patterns(self, data):
        patterns = []
        if "text" in data:
            if len(data["text"]) > 500:
                patterns.append("long_text")
            if re.search(r'\d{4,}', data["text"]):
                patterns.append("contains_numbers")
        return patterns
    
    def assess_risk(self, data):
        risk_factors = 0
        if "text" in data and len(data["text"]) > 1000:
            risk_factors += 1
        if "urgency" in data and data["urgency"] == "high":
            risk_factors += 2
        return ["low", "medium", "high"][min(risk_factors, 2)]
    
    def generate_recommendations(self, data):
        recommendations = []
        risk = self.assess_risk(data)
        
        if risk == "high":
            recommendations.append("immediate_review_required")
        if "contains_numbers" in self.detect_patterns(data):
            recommendations.append("verify_numeric_data")
            
        return recommendations

# Global instances
behavior_analyzer = BehavioralAnalyzer()
forensic_analyzer = ForensicAnalyzer()
