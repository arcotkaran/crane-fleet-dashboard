#!/bin/bash

# Exit on unexpected errors
set -e

# Function to check if a service is running
# Returns 0 if running, non-zero if stopped
is_running() {
    service "$1" status >/dev/null 2>&1
}

# Function to safely stop a service
stop_service() {
    local svc="$1"
    echo "--> Stopping $svc service..."
    service "$svc" stop

    # Verify service stopped
    if is_running "$svc"; then
        echo "ERROR: Failed to stop $svc. Aborting sequence." >&2
        exit 1
    else
        echo "SUCCESS: $svc is stopped."
    fi
}

# Function to safely start a service
start_service() {
    local svc="$1"
    echo "--> Starting $svc service..."
    service "$svc" start

    # Verify service started
    if is_running "$svc"; then
        echo "SUCCESS: $svc is running."
    else
        echo "ERROR: Failed to start $svc. Aborting sequence." >&2
        exit 1
    fi
}

# ==================== MAIN FLOW ====================

# 1. Stop Gateway
stop_service "gateway"

# 2. Stop TSDB
stop_service "tsdb"

# 3. Stop TSAPI
stop_service "tsapi"

echo "----------------------------------------"
echo "All services stopped successfully. Starting recovery..."
echo "----------------------------------------"

# 4. Start TSDB
start_service "tsdb"

# 5. Start TSAPI
start_service "tsapi"

# 6. Start Gateway
start_service "gateway"

echo "----------------------------------------"
echo "Process completed successfully!"
