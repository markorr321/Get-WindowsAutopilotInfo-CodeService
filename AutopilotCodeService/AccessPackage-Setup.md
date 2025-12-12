# Access Package Setup Guide

This guide walks you through setting up an Entra ID Access Package that triggers the Logic App when access is granted.

## Prerequisites

- Entra ID P2 license (for Access Packages)
- Logic App deployed and configured
- Teams Incoming Webhook URL

## Step 1: Create a Catalog

1. Go to **Azure Portal** → **Entra ID** → **Identity Governance** → **Catalogs**
2. Click **New catalog**
3. Name: `Autopilot Registration`
4. Description: `Self-service Autopilot device registration`
5. Enabled: Yes
6. Click **Create**

## Step 2: Create an Access Package

1. Go to **Identity Governance** → **Access packages**
2. Click **New access package**
3. **Basics:**
   - Name: `Autopilot Registration Access`
   - Description: `Request a one-time code to register a device with Windows Autopilot`
   - Catalog: `Autopilot Registration`

4. **Resource roles:**
   - Skip this (we're not granting actual resource access, just triggering the Logic App)

5. **Requests:**
   - Who can request: `For users in your directory`
   - Select users/groups who should be able to request codes
   - Require approval: Yes/No (your choice)
   - If yes, select approvers

6. **Requestor information:**
   - Add a question: "Group Tag (optional)"
   - Type: Short text
   - Required: No

7. **Lifecycle:**
   - Access expires: After 1 hour
   - Users can request specific timeline: No

8. **Custom extension (IMPORTANT):**
   - This is where we trigger the Logic App
   - Click **Add custom extension**
   - Select **Call a Logic App**
   - Select your deployed Logic App
   - Configure to trigger on: **Assignment created**

## Step 3: Configure the Logic App Trigger

The Logic App needs to be configured to receive the Access Package assignment event.

### Option A: HTTP Trigger (Simpler)

1. In your Logic App, use an HTTP trigger
2. Copy the HTTP POST URL
3. In the Access Package custom extension, use this URL

### Option B: Event Grid (More Robust)

1. Create an Event Grid subscription for Access Package events
2. Configure the Logic App to trigger on Event Grid events

## Step 4: Test the Flow

1. Go to **myaccess.microsoft.com**
2. Click **Access packages**
3. Find **Autopilot Registration Access**
4. Click **Request**
5. Fill in the Group Tag if needed
6. Submit
7. Check Teams for the code message

## Troubleshooting

### Code not received in Teams
- Check Logic App run history for errors
- Verify Teams webhook URL is correct
- Check Table Storage for the code entry

### Code validation fails
- Verify Function App is running
- Check Function App logs
- Ensure Table Storage connection string is correct

## Security Considerations

1. **Limit who can request:** Only allow specific groups to request codes
2. **Require approval:** For sensitive environments, require manager approval
3. **Audit logging:** All requests are logged in Entra ID audit logs
4. **Short expiry:** Codes expire in 1 hour by default
5. **Single use:** Codes can only be used once
