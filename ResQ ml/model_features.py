"""
Shared feature extraction functions for disaster classification
This module must be imported before loading the model
"""

import numpy as np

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

def extract_keyword_features(X):
    """
    Extract keyword-based features from text
    Returns: [total_keyword_count, urgency_flag, text_length, exclamation_marks]
    """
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
