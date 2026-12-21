package com.example.webrtctest;

import android.app.Activity;
import android.os.Bundle;
import android.text.InputType;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;

import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public class MainActivity extends Activity {

    static {
        System.loadLibrary("napoleon_webrtc_jni");
    }

    private final ExecutorService executor =
            Executors.newSingleThreadExecutor();

    private native String nativeRunLocalSmokeTest();

    private native String nativeRunLanSmokeTest(String hostAddress);

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        LinearLayout layout = new LinearLayout(this);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setPadding(32, 48, 32, 32);

        TextView title = new TextView(this);
        title.setText("Android WebRTC DataChannel Test");
        title.setTextSize(22);
        layout.addView(title);

        TextView result = new TextView(this);
        result.setText("Select a test to run.");
        result.setTextSize(16);
        layout.addView(result);

        TextView lanLabel = new TextView(this);
        lanLabel.setText("Windows PC LAN IPv4 address");
        lanLabel.setTextSize(16);
        layout.addView(lanLabel);

        EditText hostAddress = new EditText(this);
        hostAddress.setSingleLine(true);
        hostAddress.setInputType(
                InputType.TYPE_CLASS_TEXT
                        | InputType.TYPE_TEXT_VARIATION_URI
        );
        hostAddress.setHint("Example: 192.168.1.10");
        layout.addView(hostAddress);

        Button lanButton = new Button(this);
        lanButton.setText("Run LAN connection test");
        layout.addView(lanButton);

        Button localButton = new Button(this);
        localButton.setText("Run WebRTC ping/pong test");
        layout.addView(localButton);

        lanButton.setOnClickListener(view -> {
            String host = hostAddress.getText().toString().trim();

            if (host.isEmpty()) {
                result.setText("Please enter the Windows PC IP address.");
                return;
            }

            setTestButtonsEnabled(lanButton, localButton, false);
            result.setText("Connecting to Windows PC: " + host);

            executor.execute(() -> {
                final String testResult = runLanNativeTest(host);

                runOnUiThread(() -> {
                    if (isFinishing() || isDestroyed()) {
                        return;
                    }
                    result.setText(testResult);
                    setTestButtonsEnabled(lanButton, localButton, true);
                });
            });
        });

        localButton.setOnClickListener(view -> {
            setTestButtonsEnabled(lanButton, localButton, false);
            result.setText("Running local WebRTC test...");

            executor.execute(() -> {
                final String testResult = runNativeTest();

                runOnUiThread(() -> {
                    if (isFinishing() || isDestroyed()) {
                        return;
                    }
                    result.setText(testResult);
                    setTestButtonsEnabled(lanButton, localButton, true);
                });
            });
        });

        setContentView(layout);
    }

    private void setTestButtonsEnabled(
            Button lanButton,
            Button localButton,
            boolean enabled
    ) {
        lanButton.setEnabled(enabled);
        localButton.setEnabled(enabled);
    }

    private String runNativeTest() {
        try {
            return nativeRunLocalSmokeTest();
        } catch (UnsatisfiedLinkError error) {
            return "JNI ERROR: " + error.getMessage();
        } catch (Exception error) {
            return "ERROR: " + error.getMessage();
        }
    }

    private String runLanNativeTest(String hostAddress) {
        try {
            return nativeRunLanSmokeTest(hostAddress);
        } catch (UnsatisfiedLinkError error) {
            return "JNI ERROR: " + error.getMessage();
        } catch (Exception error) {
            return "ERROR: " + error.getMessage();
        }
    }

    @Override
    protected void onDestroy() {
        executor.shutdown();
        super.onDestroy();
    }
}
