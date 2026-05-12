import os
import time
import numpy as np
import pandas as pd
from datetime import datetime
from sklearn.preprocessing import StandardScaler
from tensorflow.keras.models import load_model

# ---------------- Config ---------------- #
model_name = "wisdm_lstm"
csv_file = "Total6_IMU.csv"
model_path = f"{model_name}_model.h5"
output_log = f"{model_name}.csv"

window_size = 60
stride = 60
sampling_rate = 30
features = ['Acc_X', 'Acc_Y', 'Acc_Z', 'Gyro_X', 'Gyro_Y', 'Gyro_Z']
label_column = "Label"

categories = [1, 2, 3, 4, 5, 6]

def decode_activity(label):
    mapping = {
        1: "Walking",
        2: "Running",
        3: "Sitting",
        4: "Standing",
        5: "Stair Down",
        6: "Stair Up"
    }
    return mapping.get(label, "Unknown")

# ---------------- Preprocessing ---------------- #
def normalize_segment(segment_array):
    """
    Normalize each feature (column) across the 60 timesteps.
    Keeps the shape (60, 6) for Conv1D.
    """
    scaler = StandardScaler()
    normalized = scaler.fit_transform(segment_array)  # shape (60, 6)
    return normalized

# ---------------- Prepare Output File ---------------- #
if not os.path.exists(output_log):
    with open(output_log, "w") as f:
        f.write("Timestamp,Actual_Label,Predicted_Label,Latency(ms),Valid\n")

# ---------------- Load Model ---------------- #
model = load_model(model_path)

# ---------------- Live Prediction ---------------- #
def live_predict():
    print("📡 Monitoring for new data in sliding windows...\nPress Ctrl+C to stop.\n")
    last_row_read = 0

    try:
        while True:
            if not os.path.exists(csv_file):
                print(f"Waiting for file {csv_file} to appear...")
                time.sleep(1)
                continue

            df = pd.read_csv(csv_file)

            # Ensure necessary columns exist
            if not all(col in df.columns for col in features + [label_column]):
                print("Missing required columns. Waiting...")
                time.sleep(1)
                continue

            total_rows = len(df)

            if total_rows >= window_size:
                while last_row_read + window_size <= total_rows:
                    window = df.iloc[last_row_read:last_row_read + window_size]
                    actual_labels = window[label_column].values

                    # Skip windows with all labels = 0
                    if np.all(actual_labels == 0):
                        print(f"🪟 Rows {last_row_read+1}-{last_row_read+window_size} → Skipped (Label 0)")
                        last_row_read += stride
                        continue

                    # Apply preprocessing
                    feature_chunk = window[features].values  # (60, 6)
                    norm_chunk = normalize_segment(feature_chunk)  # (60, 6)

                    # Model expects (1, 60, 6)
                    X_input = norm_chunk[np.newaxis, ...]

                    # Prediction
                    start_time = time.time()
                    prediction = model.predict(X_input, verbose=0)[0]
                    latency_ms = round((time.time() - start_time) * 1000, 2)

                    predicted_label = categories[np.argmax(prediction)]
                    decoded_pred = decode_activity(predicted_label)

                    # Actual label = majority vote in window
                    actual_labels = actual_labels[actual_labels != 0]
                    actual_label = np.bincount(actual_labels).argmax() if len(actual_labels) > 0 else 0
                    #actual_label = np.bincount(actual_labels.astype(int)).argmax() if len(actual_labels) > 0 else 0
                    decoded_actual = decode_activity(actual_label)

                    timestamp = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
                    match = "✅" if predicted_label == actual_label else "❌"

                    print(f"🪟 Rows {last_row_read+1}-{last_row_read+window_size} → "
                          f"Predicted: {decoded_pred} ({predicted_label}) | "
                          f"Actual: {decoded_actual} ({actual_label}) {match} | "
                          f"Latency: {latency_ms} ms")

                    # Save log
                    with open(output_log, "a") as f:
                        f.write(f"{timestamp},{decoded_actual},{decoded_pred},{latency_ms},{int(predicted_label == actual_label)}\n")


                    last_row_read += stride

            time.sleep(1 / sampling_rate)

    except KeyboardInterrupt:
        print("\n⛔ Stopped by user.")

# ---------------- Run ---------------- #
if __name__ == "__main__":
    live_predict()
