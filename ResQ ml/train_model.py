"""
Training script - uses model_features module
"""

import pandas as pd
import numpy as np
import os
import joblib
from datetime import datetime
from sklearn.model_selection import train_test_split
from sklearn.pipeline import Pipeline, FeatureUnion
from sklearn.feature_extraction.text import TfidfVectorizer
from sklearn.preprocessing import StandardScaler, FunctionTransformer
from sklearn.ensemble import RandomForestClassifier, GradientBoostingClassifier, VotingClassifier
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import classification_report, confusion_matrix, f1_score
from xgboost import XGBClassifier
import warnings

# Import shared feature functions
from model_features import keyword_features_wrapper, ESCALATION_WORDS

warnings.filterwarnings('ignore')

# Configuration
DATA_PATH = '/Users/aniketkumar/Desktop/ResQ ml/sos_sample.csv'
MODEL_PATH = 'models/best_disaster_model.joblib'

SEVERITY_LABELS = {
    4: "CRITICAL - Immediate Response Required",
    3: "HIGH - Urgent Response Needed",
    2: "MODERATE - Standard Response",
    1: "LOW - Monitor Situation",
    0: "MINIMAL - Informational Only"
}

def load_and_clean_data(data_path):
    """Load and clean CSV data"""
    print(f"📂 Loading data from: {data_path}")
    df = pd.read_csv(data_path)
    
    print(f"📊 Initial dataset size: {len(df)} samples")
    
    # Handle NaN values
    df = df[df['label'].notna()]
    df = df[~df['label'].isin([np.inf, -np.inf])]
    df['message'] = df['message'].fillna('').astype(str)
    df['label'] = pd.to_numeric(df['label'], errors='coerce')
    df = df[df['label'].notna()]
    df['label'] = df['label'].astype(int)
    
    # Validate label range
    valid_labels = df['label'].between(0, 4)
    df = df[valid_labels]
    
    print(f"✅ Cleaned dataset: {len(df)} samples")
    print(f"✅ Label distribution:\n{df['label'].value_counts().sort_index()}")
    
    return df

def train_model(data_path=DATA_PATH, model_output_path=MODEL_PATH, model_type='ensemble'):
    """Train the disaster severity classification model"""
    
    df = load_and_clean_data(data_path)
    
    # Apply escalation rules
    def apply_label_override(row):
        text = row['message'].lower()
        if any(w in text for w in ESCALATION_WORDS):
            return max(row['label'], 4)
        return row['label']
    
    df['label'] = df.apply(apply_label_override, axis=1)
    print("✅ Applied escalation rules")
    
    X = df['message']
    y = df['label']
    
    min_count = df['label'].value_counts().min()
    stratify_arg = y if min_count >= 2 else None
    
    X_train, X_test, y_train, y_test = train_test_split(
        X, y, test_size=0.15, random_state=42, stratify=stratify_arg
    )
    
    print(f"🔧 Training set: {len(X_train)} | Test set: {len(X_test)}")
    
    # Build pipeline
    tfidf = TfidfVectorizer(
        stop_words='english',
        max_features=8000,
        ngram_range=(1, 3),
        min_df=2,
        max_df=0.95,
        sublinear_tf=True
    )
    
    feature_union = FeatureUnion([
        ('tfidf', Pipeline([('vectorizer', tfidf)])),
        ('keywords', Pipeline([
            ('keyword_extractor', FunctionTransformer(keyword_features_wrapper, validate=False)),
            ('scaler', StandardScaler())
        ]))
    ])
    
    # Ensemble classifier
    lr = LogisticRegression(max_iter=2000, class_weight='balanced', random_state=42)
    rf = RandomForestClassifier(n_estimators=200, max_depth=15, class_weight='balanced', 
                                random_state=42, n_jobs=-1)
    xgb = XGBClassifier(n_estimators=150, max_depth=7, learning_rate=0.1, 
                       random_state=42, eval_metric='mlogloss', use_label_encoder=False)
    gb = GradientBoostingClassifier(n_estimators=150, max_depth=7, learning_rate=0.1, 
                                   random_state=42)
    
    classifier = VotingClassifier(
        estimators=[('lr', lr), ('rf', rf), ('xgb', xgb), ('gb', gb)],
        voting='soft',
        n_jobs=-1
    )
    
    pipeline = Pipeline([
        ('features', feature_union),
        ('classifier', classifier)
    ])
    
    print("🚀 Training model...")
    pipeline.fit(X_train, y_train)
    
    # Evaluate
    y_pred = pipeline.predict(X_test)
    
    print("\n" + "="*60)
    print("📈 CLASSIFICATION REPORT")
    print("="*60)
    print(classification_report(y_test, y_pred, zero_division=0))
    
    print("="*60)
    print("📊 CONFUSION MATRIX")
    print("="*60)
    print(confusion_matrix(y_test, y_pred))
    
    f1 = f1_score(y_test, y_pred, average='weighted')
    print(f"\n🎯 Weighted F1 Score: {f1:.4f}")
    
    # Save model
    os.makedirs(os.path.dirname(model_output_path), exist_ok=True)
    joblib.dump(pipeline, model_output_path)
    print(f"\n✅ Model saved to: {model_output_path}")
    
    return pipeline

if __name__ == "__main__":
    train_model()
