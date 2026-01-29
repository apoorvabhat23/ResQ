"""
Disaster Management Priority System - FIXED VERSION
Handles NaN values and data quality issues
"""

import pandas as pd
import numpy as np
import os
import joblib
from datetime import datetime
from sklearn.model_selection import train_test_split, cross_val_score
from sklearn.pipeline import Pipeline, FeatureUnion
from sklearn.feature_extraction.text import TfidfVectorizer
from sklearn.preprocessing import StandardScaler, FunctionTransformer
from sklearn.linear_model import LogisticRegression
from sklearn.ensemble import RandomForestClassifier, GradientBoostingClassifier, VotingClassifier
from sklearn.metrics import classification_report, confusion_matrix, f1_score
from xgboost import XGBClassifier
import warnings
warnings.filterwarnings('ignore')


# CONFIGURATION


DATA_PATH = '/Users/aniketkumar/Desktop/ResQ ml/sos_sample.csv'
MODEL_PATH = 'models/best_disaster_model.joblib'

# Keywords for urgency detection
KEYWORDS = [
    'trapped', 'collapsed', 'fire', 'smoke', 'bleeding', 'injury', 'urgent', 
    'help', 'flood', 'evacuate', 'earthquake', 'ambulance', 'rescue', 'stuck', 
    'storm', 'unconscious', 'no pulse', 'immediately', 'now', 'under rubble',
    'safe', 'no danger', 'power restored', 'critical', 'emergency', 'dying',
    'severe', 'casualties', 'victims', 'disaster', 'destroyed', 'damage',
    'explosion', 'tsunami', 'cyclone', 'tornado', 'landslide', 'avalanche'
]

ESCALATION_WORDS = {
    'trapped', 'bleeding', 'collapsed', 'fire', 'urgent', 'help', 
    'ambulance', 'rescue', 'unconscious', 'no pulse', 'immediately', 
    'now', 'dying', 'critical', 'severe', 'casualties', 'explosion'
}

SEVERITY_LABELS = {
    4: "CRITICAL - Immediate Response Required",
    3: "HIGH - Urgent Response Needed",
    2: "MODERATE - Standard Response",
    1: "LOW - Monitor Situation",
    0: "MINIMAL - Informational Only"
}


# DATA CLEANING FUNCTION (CRITICAL FIX)


def load_and_clean_data(data_path):
    """
    Load CSV and handle NaN/missing values properly
    
    Args:
        data_path: Path to CSV file
    
    Returns:
        Cleaned DataFrame with message and label columns
    """
    print(f" Loading data from: {data_path}")
    df = pd.read_csv(data_path)
    
    print(f" Initial dataset size: {len(df)} samples")
    print(f" Columns found: {list(df.columns)}")
    
    # Check if required columns exist
    if 'message' not in df.columns or 'label' not in df.columns:
        print("  Required columns not found. Attempting to detect columns...")
        # Try to find text column
        text_cols = [col for col in df.columns if df[col].dtype == 'object']
        if text_cols:
            df = df.rename(columns={text_cols[0]: 'message'})
            print(f" Using '{text_cols[0]}' as message column")
        
        # Try to find label column
        num_cols = [col for col in df.columns if df[col].dtype in ['int64', 'float64']]
        if num_cols:
            df = df.rename(columns={num_cols[0]: 'label'})
            print(f" Using '{num_cols[0]}' as label column")
    
    # Handle NaN values in label column ***
    print("\n Cleaning data...")
    
    # Check for NaN in labels
    nan_count = df['label'].isna().sum()
    if nan_count > 0:
        print(f" Found {nan_count} NaN values in label column")
    
    # Check for infinite values
    inf_count = np.isinf(df['label']).sum() if df['label'].dtype == 'float64' else 0
    if inf_count > 0:
        print(f"  Found {inf_count} infinite values in label column")
    
    # Drop rows with NaN/inf labels (most reliable)
    original_len = len(df)
    df = df[df['label'].notna()]  # Remove NaN
    df = df[~df['label'].isin([np.inf, -np.inf])]  # Remove infinite values
    
    if len(df) < original_len:
        print(f" Removed {original_len - len(df)} rows with invalid labels")
    
    # Fill NaN in message column
    df['message'] = df['message'].fillna('').astype(str)
    
    # Convert label to integer safely,First convert to float, then to int
    df['label'] = pd.to_numeric(df['label'], errors='coerce')  # Convert to numeric, NaN for errors
    df = df[df['label'].notna()]  # Remove any new NaNs from conversion
    df['label'] = df['label'].astype(int)
    
    # Validate label range (should be 0-4 for severity)
    valid_labels = df['label'].between(0, 4)
    if not valid_labels.all():
        print(f"  Found {(~valid_labels).sum()} labels outside range 0-4")
        df = df[valid_labels]
    
    print(f"Final cleaned dataset: {len(df)} samples")
    print(f" Label distribution:\n{df['label'].value_counts().sort_index()}")
    
    return df


# FEATURE EXTRACTION FUNCTIONS


def extract_keyword_features(X):
    """Extract keyword-based features from text"""
    out = []
    for text in X:
        t = str(text).lower()
        counts = [t.count(k) if ' ' in k else t.split().count(k) for k in KEYWORDS]
        total_keyword_count = sum(counts)
        urgency_flag = int(any(w in t for w in ESCALATION_WORDS))
        text_length = len(t.split())
        exclamation_count = t.count('!')
        out.append([total_keyword_count, urgency_flag, text_length, exclamation_count])
    return np.array(out)

def keyword_features_wrapper(X):
    """Wrapper for sklearn FunctionTransformer"""
    X = np.asarray(X).ravel()
    return extract_keyword_features(X)


# MODEL TRAINING


def train_best_model(data_path=DATA_PATH, model_output_path=MODEL_PATH, 
                     test_size=0.15, random_state=42, model_type='ensemble'):
    """
    Train the best disaster severity classification model
    """
    # Use the new cleaning function
    df = load_and_clean_data(data_path)
    
    # Check if we have enough data
    if len(df) < 10:
        raise ValueError(f"Not enough data to train model. Only {len(df)} samples found.")
    
    # Apply rule-based escalation
    def apply_label_override(row):
        text = row['message'].lower()
        if any(w in text for w in ESCALATION_WORDS):
            return max(row['label'], 4)
        return row['label']
    
    df['label'] = df.apply(apply_label_override, axis=1)
    print(" Applied escalation rules for critical keywords")
    
    # Prepare train/test split
    X = df['message']
    y = df['label']
    
    # Check if stratification is possible
    min_count = df['label'].value_counts().min()
    stratify_arg = y if min_count >= 2 else None
    
    if stratify_arg is None:
        print("  Some classes have only 1 sample. Using random split without stratification.")
    
    X_train, X_test, y_train, y_test = train_test_split(
        X, y, test_size=test_size, random_state=random_state, stratify=stratify_arg
    )
    
    print(f" Training set: {len(X_train)} | Test set: {len(X_test)}")
    
    # Build feature extraction pipeline
    tfidf = TfidfVectorizer(
        stop_words='english',
        max_features=8000,
        ngram_range=(1, 3),
        min_df=2,
        max_df=0.95,
        sublinear_tf=True
    )
    
    feature_union = FeatureUnion([
        ('tfidf', Pipeline([
            ('vectorizer', tfidf)
        ])),
        ('keywords', Pipeline([
            ('keyword_extractor', FunctionTransformer(keyword_features_wrapper, validate=False)),
            ('scaler', StandardScaler())
        ]))
    ])
    
    # Select classifier
    print(f" Training model type: {model_type.upper()}")
    
    if model_type == 'xgboost':
        classifier = XGBClassifier(
            n_estimators=200,
            max_depth=7,
            learning_rate=0.1,
            subsample=0.8,
            colsample_bytree=0.8,
            random_state=random_state,
            eval_metric='mlogloss',
            use_label_encoder=False
        )
    
    elif model_type == 'random_forest':
        classifier = RandomForestClassifier(
            n_estimators=300,
            max_depth=15,
            min_samples_split=5,
            min_samples_leaf=2,
            class_weight='balanced',
            random_state=random_state,
            n_jobs=-1
        )
    
    elif model_type == 'gradient_boost':
        classifier = GradientBoostingClassifier(
            n_estimators=200,
            max_depth=7,
            learning_rate=0.1,
            subsample=0.8,
            random_state=random_state
        )
    
    elif model_type == 'ensemble':
        lr = LogisticRegression(max_iter=2000, class_weight='balanced', random_state=random_state)
        rf = RandomForestClassifier(n_estimators=200, max_depth=15, class_weight='balanced', 
                                    random_state=random_state, n_jobs=-1)
        xgb = XGBClassifier(n_estimators=150, max_depth=7, learning_rate=0.1, 
                           random_state=random_state, eval_metric='mlogloss', use_label_encoder=False)
        gb = GradientBoostingClassifier(n_estimators=150, max_depth=7, learning_rate=0.1, 
                                       random_state=random_state)
        
        classifier = VotingClassifier(
            estimators=[('lr', lr), ('rf', rf), ('xgb', xgb), ('gb', gb)],
            voting='soft',
            n_jobs=-1
        )
    
    else:
        classifier = LogisticRegression(
            max_iter=2000,
            class_weight='balanced',
            random_state=random_state,
            solver='saga',
            penalty='l2'
        )
    
    # Create full pipeline
    pipeline = Pipeline([
        ('features', feature_union),
        ('classifier', classifier)
    ])
    
    # Train the model
    print(" Training model...")
    pipeline.fit(X_train, y_train)
    
    # Evaluate
    y_pred = pipeline.predict(X_test)
    
    print("\n" + "="*60)
    print(" CLASSIFICATION REPORT")
    print("="*60)
    print(classification_report(y_test, y_pred, zero_division=0))
    
    print("="*60)
    print(" CONFUSION MATRIX")
    print("="*60)
    print(confusion_matrix(y_test, y_pred))
    
    f1 = f1_score(y_test, y_pred, average='weighted')
    print(f"\n Weighted F1 Score: {f1:.4f}")
    
    # Save model
    os.makedirs(os.path.dirname(model_output_path), exist_ok=True)
    joblib.dump(pipeline, model_output_path)
    print(f"\n Model saved to: {model_output_path}")
    
    return pipeline


# PREDICTION & PRIORITY SYSTEM


def load_model(model_path=MODEL_PATH):
    """Load trained model from disk"""
    if not os.path.exists(model_path):
        raise FileNotFoundError(f"Model not found at {model_path}. Train the model first!")
    return joblib.load(model_path)

def predict_single_request(pipeline, disaster_type, description, location, severity=None):
    """Predict severity for a single disaster request"""
    full_message = f"{disaster_type} {description} at {location}"
    
    if severity is None:
        predicted_severity = int(pipeline.predict([full_message])[0])
        proba = pipeline.predict_proba([full_message])[0]
        confidence = float(max(proba))
    else:
        predicted_severity = int(severity)
        confidence = 1.0
    
    priority_score = predicted_severity * 100 + confidence * 10
    
    return {
        'disaster_type': disaster_type,
        'description': description,
        'location': location,
        'severity_level': predicted_severity,
        'severity_label': SEVERITY_LABELS.get(predicted_severity, "Unknown"),
        'confidence': round(confidence, 3),
        'priority_score': round(priority_score, 2),
        'timestamp': datetime.now().isoformat()
    }

def process_multiple_requests(pipeline, requests):
    """Process multiple disaster requests and rank by priority"""
    results = []
    
    for req in requests:
        result = predict_single_request(
            pipeline=pipeline,
            disaster_type=req.get('disaster_type', 'others'),
            description=req.get('description', ''),
            location=req.get('location', 'Unknown'),
            severity=req.get('severity')
        )
        results.append(result)
    
    df = pd.DataFrame(results)
    df = df.sort_values('priority_score', ascending=False).reset_index(drop=True)
    df.insert(0, 'rank', range(1, len(df) + 1))
    
    return df

def get_priority_color(severity_level):
    """Get color code for UI display"""
    colors = {
        4: "#D32F2F",  # Red
        3: "#F57C00",  # Orange
        2: "#FBC02D",  # Yellow
        1: "#388E3C",  # Green
        0: "#0288D1"   # Blue
    }
    return colors.get(severity_level, "#757575")


# MAIN EXECUTION


def main():
    """Main execution flow"""
    print("="*60)
    print(" DISASTER MANAGEMENT - BEST MODEL TRAINING")
    print("="*60)
    
    # Train or load model
    if not os.path.exists(MODEL_PATH):
        print("\n  No trained model found. Training new model...")
        if os.path.exists(DATA_PATH):
            # Train final model
            pipeline = train_best_model(model_type='ensemble')
        else:
            print(f" Training data not found at {DATA_PATH}")
            return
    else:
        print(f"\n Loading existing model from {MODEL_PATH}")
        pipeline = load_model()
    
    # Sample disaster requests
    print("\n" + "="*60)
    print(" PROCESSING SAMPLE REQUESTS")
    print("="*60)
    
    sample_requests = [
        {
            'disaster_type': 'fire',
            'description': 'Building collapsed, people trapped under rubble, bleeding injuries, need immediate help!',
            'location': 'Downtown Mumbai, MG Road'
        },
        {
            'disaster_type': 'flood',
            'description': 'Water levels rising rapidly, need evacuation support now! Critical situation',
            'location': 'Kerala District, Alappuzha'
        },
        {
            'disaster_type': 'earthquake',
            'description': 'People stuck in elevator, building shaking, help needed urgently',
            'location': 'Delhi NCR, Gurgaon Sector 29'
        },
        {
            'disaster_type': 'medicine',
            'description': 'Need medical supplies for injured, no immediate danger, stable condition',
            'location': 'Chennai General Hospital'
        },
        {
            'disaster_type': 'others',
            'description': 'Power restored, situation under control, all safe',
            'location': 'Bangalore, Whitefield Area'
        }
    ]
    
    # Process and rank
    priority_queue = process_multiple_requests(pipeline, sample_requests)
    
    # Display results
    print("\n" + "="*60)
    print(" PRIORITY QUEUE (Sorted by Urgency)")
    print("="*60)
    print(priority_queue.to_string(index=False))
    
    # Save to CSV
    output_file = 'disaster_priority_queue.csv'
    priority_queue.to_csv(output_file, index=False)
    print(f"\n Results saved to: {output_file}")
    
    # Display color codes
    print("\n" + "="*60)
    print(" COLOR CODES FOR UI (Flutter)")
    print("="*60)
    for level in sorted(SEVERITY_LABELS.keys(), reverse=True):
        color = get_priority_color(level)
        print(f"Severity {level} ({SEVERITY_LABELS[level]}): {color}")
    
    print("\n Processing complete!")

if __name__ == "__main__":
    main()
