# -*- coding: utf-8 -*-
import re
from collections import Counter

class ArabicBabyProcessor:
    def __init__(self):
        self.dialects = {
            'egyptian': ['ايوه', 'بص', 'يعني', 'تمام', 'فعلا', 'يا باشا', 'ماشي'],
            'gulf': ['شلون', 'شنو', 'وايد', 'عسب', 'يبل', 'الله يعطيك العافية'],
            'levantine': ['شو', 'ليش', 'هيك', 'بدو', 'عم', 'كيفك', 'يا حبيبي'],
            'maghrebi': ['واش', 'راه', 'باهي', 'مزيان', 'ولا', 'الله يبارك'],
            'modern_standard': ['نعم', 'كيف', 'ماذا', 'أين', 'لماذا']
        }
        
        self.basic_vocab = {
            'greetings': ['مرحبا', 'اهلا', 'السلام عليكم', 'اهلاً وسهلاً', 'صباح الخير'],
            'questions': ['كيف', 'متى', 'اين', 'لماذا', 'ماذا', 'كم', 'أي'],
            'responses': ['نعم', 'لا', 'ربما', 'حسنا', 'طيب', 'ممتاز', 'جيد'],
            'emotions': ['سعيد', 'حزين', 'غاضب', 'متفائل', 'متشائم', 'مرتاح']
        }
    
    def normalize_arabic(self, text):
        """تطبيع النص العربي - إزالة التشكيل وتوحيد الحروف"""
        if not text:
            return ""
            
        # إزالة التشكيل
        text = re.sub(r'[\u064b-\u0652]', '', text)
        
        # توحيد الهمزات والألف
        text = text.replace('أ', 'ا').replace('إ', 'ا').replace('آ', 'ا')
        text = text.replace('ة', 'ه').replace('ى', 'ي')
        
        # إزالة المسافات الزائدة
        text = re.sub(r'\s+', ' ', text).strip()
        
        return text
    
    def detect_dialect(self, text):
        """كشف اللهجة من النص"""
        text = self.normalize_arabic(text.lower())
        scores = {}
        
        for dialect, words in self.dialects.items():
            score = sum(1 for word in words if word in text)
            scores[dialect] = score
        
        if not scores:
            return 'modern_standard', 0
            
        best_dialect, best_score = max(scores.items(), key=lambda x: x[1])
        return best_dialect, best_score / len(text) if text else 0
    
    def analyze_sentiment(self, text):
        """تحليل المشاعر البسيط"""
        positive = ['جميل', 'رائع', 'ممتاز', 'حلو', 'يسلم', 'عظيم', 'راحة', 'سعيد']
        negative = ['سيء', 'زفت', 'مش حلو', 'تعبان', 'غبي', 'مزعج', 'سيئ', 'تعيس']
        
        text = self.normalize_arabic(text.lower())
        pos_score = sum(1 for word in positive if word in text)
        neg_score = sum(1 for word in negative if word in text)
        
        if pos_score > neg_score:
            return 'ايجابي', pos_score
        elif neg_score > pos_score:
            return 'سلبي', neg_score
        else:
            return 'محايد', 0
    
    def extract_keywords(self, text, max_words=10):
        """استخراج الكلمات المفتاحية"""
        text = self.normalize_arabic(text)
        words = re.findall(r'\b\w{3,}\b', text)
        return [word for word, count in Counter(words).most_common(max_words)]

# النسخة الطفل
arabic_baby = ArabicBabyProcessor()
