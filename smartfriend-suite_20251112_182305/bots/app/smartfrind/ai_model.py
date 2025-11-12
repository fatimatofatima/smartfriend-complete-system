# النموذج الذكي الموحد - يا ابن المتناكة
import torch
import torch.nn as nn
from transformers import AutoModel, AutoTokenizer
from config_unified import UnifiedConfig as config

class SmartAIModel(nn.Module):
    def __init__(self):
        super().__init__()
        self.tokenizer = AutoTokenizer.from_pretrained(config.MODEL_NAME)
        self.base_model = AutoModel.from_pretrained(config.MODEL_NAME)
        self.classifier = nn.Sequential(
            nn.Linear(768, 512),
            nn.ReLU(),
            nn.Dropout(0.3),
            nn.Linear(512, 256),
            nn.ReLU(),
            nn.Linear(256, 128),
            nn.Linear(128, 5)  # 5 فئات
        )
    
    def forward(self, input_ids, attention_mask):
        outputs = self.base_model(input_ids=input_ids, attention_mask=attention_mask)
        return self.classifier(outputs.pooler_output)
    
    def predict_category(self, text):
        """توقع فئة النص - يا ابن الزنا"""
        inputs = self.tokenizer(text, return_tensors="pt", truncation=True, padding=True)
        with torch.no_grad():
            outputs = self.forward(inputs["input_ids"], inputs["attention_mask"])
            predicted_class = torch.argmax(outputs, dim=1).item()
        return predicted_class

class EmotionalIntelligence:
    def __init__(self):
        self.emotion_lexicon = {
            'positive': ['محب', 'سعيد', 'رائع', 'جميل', 'ممتاز', 'شكرا'],
            'negative': ['غاضب', 'سيء', 'مشكلة', 'خطأ', 'لا يعمل']
        }
    
    def analyze_sentiment(self, text):
        """تحليل المشاعر - يا ابن العرص"""
        positive_words = self.emotion_lexicon['positive']
        negative_words = self.emotion_lexicon['negative']
        
        positive_count = sum(1 for word in text.split() if word in positive_words)
        negative_count = sum(1 for word in text.split() if word in negative_words)
        
        if positive_count > negative_count:
            return 'positive', positive_count/(positive_count+negative_count+1e-8)
        elif negative_count > positive_count:
            return 'negative', negative_count/(positive_count+negative_count+1e-8)
        else:
            return 'neutral', 0.5
