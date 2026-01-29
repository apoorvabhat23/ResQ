"""
ResQ Disaster Management - FastAPI Server
IMPORTANT: Import model_features BEFORE loading model
"""

from fastapi import FastAPI, HTTPException, status
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field
from typing import List, Optional
import joblib
import os
from datetime import datetime
import uvicorn

# CRITICAL: Import feature functions BEFORE loading model
from model_features import keyword_features_wrapper, KEYWORDS, ESCALATION_WORDS

# Configuration
MODEL_PATH = 'models/best_disaster_model.joblib'

SEVERITY_LABELS = {
    4: "CRITICAL - Immediate Response Required",
    3: "HIGH - Urgent Response Needed",
    2: "MODERATE - Standard Response",
    1: "LOW - Monitor Situation",
    0: "MINIMAL - Informational Only"
}

# Pydantic Models
class DisasterRequest(BaseModel):
    disaster_type: str = Field(..., description="Type: medicine, fire, flood, earthquake, others")
    description: str = Field(..., description="Detailed description of the emergency")
    location: str = Field(..., description="Location of the disaster")
    severity: Optional[int] = Field(None, ge=0, le=4, description="Manual severity override")

    class Config:
        json_schema_extra = {
            "example": {
                "disaster_type": "fire",
                "description": "Building collapsed, people trapped",
                "location": "Mumbai, MG Road"
            }
        }


class DisasterResponse(BaseModel):
    disaster_type: str
    description: str
    location: str
    severity_level: int
    severity_label: str
    confidence: float
    priority_score: float
    color_code: str
    timestamp: str


class BatchDisasterRequest(BaseModel):
    requests: List[DisasterRequest]


class BatchDisasterResponse(BaseModel):
    total_requests: int
    results: List[dict]
    processing_time: str


class HealthResponse(BaseModel):
    status: str
    model_loaded: bool
    model_path: str
    timestamp: str


# Initialize FastAPI
app = FastAPI(
    title="ResQ Disaster Management API",
    description="ML-powered disaster severity prediction",
    version="1.0.0"
)

# ✅ CORS Configuration — required for Flutter access
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],  # For production, replace with specific domain/IP
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Global model variable
pipeline = None


@app.on_event("startup")
async def load_model():
    """Load ML model at startup"""
    global pipeline
    try:
        if os.path.exists(MODEL_PATH):
            pipeline = joblib.load(MODEL_PATH)
            print(f"✅ Model loaded successfully from {MODEL_PATH}")
        else:
            print(f"⚠️ Model not found at {MODEL_PATH}")
            print("Run: python train_model.py to create model.")
    except Exception as e:
        print(f"❌ Error loading model: {e}")
        raise


# Helper Functions
def get_priority_color(severity_level: int) -> str:
    colors = {
        4: "#D32F2F",
        3: "#F57C00",
        2: "#FBC02D",
        1: "#388E3C",
        0: "#0288D1"
    }
    return colors.get(severity_level, "#757575")


def predict_single(
    disaster_type: str,
    description: str,
    location: str,
    severity: Optional[int] = None
) -> dict:
    """Predict severity for a single request"""
    if pipeline is None:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Model not loaded"
        )

    # Combine all text features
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
        'color_code': get_priority_color(predicted_severity),
        'timestamp': datetime.now().isoformat()
    }


# Routes
@app.get("/", tags=["General"])
async def root():
    return {
        "message": "ResQ Disaster Management API is running.",
        "version": "1.0.0",
        "docs": "/docs"
    }


@app.get("/health", response_model=HealthResponse, tags=["General"])
async def health_check():
    return {
        "status": "healthy" if pipeline is not None else "model_not_loaded",
        "model_loaded": pipeline is not None,
        "model_path": MODEL_PATH,
        "timestamp": datetime.now().isoformat()
    }


@app.post("/predict", response_model=DisasterResponse, tags=["Prediction"])
async def predict_disaster(request: DisasterRequest):
    """Predict severity for a single disaster"""
    try:
        print(f"📩 Incoming request: {request.dict()}")
        result = predict_single(
            disaster_type=request.disaster_type,
            description=request.description,
            location=request.location,
            severity=request.severity
        )
        print(f"✅ Prediction result: {result}")
        return result
    except Exception as e:
        print(f"❌ Prediction error: {e}")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"Prediction error: {str(e)}"
        )


@app.post("/predict/batch", response_model=BatchDisasterResponse, tags=["Prediction"])
async def predict_batch(batch_request: BatchDisasterRequest):
    """Process multiple disasters with priority ranking"""
    start_time = datetime.now()
    try:
        results = [
            predict_single(
                disaster_type=req.disaster_type,
                description=req.description,
                location=req.location,
                severity=req.severity
            )
            for req in batch_request.requests
        ]
        results.sort(key=lambda x: x['priority_score'], reverse=True)

        for rank, result in enumerate(results, start=1):
            result['rank'] = rank

        processing_time = (datetime.now() - start_time).total_seconds()
        return {
            "total_requests": len(results),
            "results": results,
            "processing_time": f"{processing_time:.3f} seconds"
        }
    except Exception as e:
        print(f"❌ Batch prediction error: {e}")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"Batch prediction error: {str(e)}"
        )


@app.get("/severity-levels", tags=["Reference"])
async def get_severity_levels():
    """Get severity level definitions"""
    return {
        level: {
            "label": SEVERITY_LABELS[level],
            "color_code": get_priority_color(level)
        }
        for level in sorted(SEVERITY_LABELS.keys(), reverse=True)
    }


if __name__ == "__main__":
    # ✅ For local Flutter dev: use host=0.0.0.0 to allow LAN connections
    uvicorn.run(
        "app:app",
        host="0.0.0.0",  # Important for Android physical device connection
        port=8000,
        reload=True,
        log_level="info"
    )
