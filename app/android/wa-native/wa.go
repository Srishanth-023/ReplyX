package wanative

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"sync"
	"time"

	"go.mau.fi/whatsmeow"
	"go.mau.fi/whatsmeow/proto/waCompanionReg"
	"go.mau.fi/whatsmeow/proto/waE2E"
	"go.mau.fi/whatsmeow/store"
	"go.mau.fi/whatsmeow/store/sqlstore"
	"go.mau.fi/whatsmeow/types/events"
	waLog "go.mau.fi/whatsmeow/util/log"
	"google.golang.org/protobuf/proto"
	_ "modernc.org/sqlite"
)

var (
	mu          sync.Mutex
	sendMu      sync.Mutex
	container   *sqlstore.Container
	client      *whatsmeow.Client
	currentPath string
	statusState = "none"
	lastErr     string
)

type statusPayload struct {
	Linked    bool   `json:"linked"`
	Connected bool   `json:"connected"`
	Status    string `json:"status"`
	Jid       string `json:"jid"`
	LastError string `json:"lastError"`
}

func digitsOnly(raw string) string {
	var b strings.Builder
	for _, r := range raw {
		if r >= '0' && r <= '9' {
			b.WriteRune(r)
		}
	}
	return b.String()
}

func ensureInitializedLocked(dbPath string) (*whatsmeow.Client, error) {
	if dbPath == "" {
		return nil, errors.New("dbPath is required")
	}
	if client != nil && currentPath == dbPath {
		return client, nil
	}
	if client != nil {
		client.Disconnect()
		client = nil
	}
	if container != nil {
		_ = container.Close()
		container = nil
	}

	store.SetOSInfo("ReplyX", [3]uint32{1, 0, 2})
	store.DeviceProps.PlatformType = waCompanionReg.DeviceProps_CHROME.Enum()

	dsn := fmt.Sprintf("file:%s?_pragma=foreign_keys(1)&_pragma=busy_timeout(5000)", dbPath)
	ctx := context.Background()
	c, err := sqlstore.New(ctx, "sqlite", dsn, waLog.Noop)
	if err != nil {
		return nil, fmt.Errorf("open whatsapp store: %w", err)
	}
	device, err := c.GetFirstDevice(ctx)
	if err != nil {
		_ = c.Close()
		return nil, fmt.Errorf("load whatsapp device: %w", err)
	}

	cli := createClientLocked(device)
	container = c
	client = cli
	currentPath = dbPath
	if cli.Store.ID != nil {
		statusState = "disconnected"
	} else {
		statusState = "none"
	}
	lastErr = ""
	return cli, nil
}

func createClientLocked(device *store.Device) *whatsmeow.Client {
	cli := whatsmeow.NewClient(device, waLog.Noop)
	cli.EnableAutoReconnect = true
	cli.AutoTrustIdentity = true
	cli.AddEventHandler(func(evt any) {
		mu.Lock()
		defer mu.Unlock()
		if client != cli {
			return
		}
		switch v := evt.(type) {
		case *events.PairSuccess:
			statusState = "connecting"
			lastErr = ""
		case *events.Connected:
			statusState = "connected"
			lastErr = ""
		case *events.Disconnected:
			if cli.Store.ID != nil {
				statusState = "disconnected"
			}
		case *events.LoggedOut:
			statusState = "logged_out"
			lastErr = fmt.Sprintf("unlinked from WhatsApp (%s)", v.Reason.String())
			if cli.Store != nil {
				_ = cli.Store.Delete(context.Background())
			}
		}
	})
	return cli
}

// Init opens the local SQLite WhatsApp session store and prepares the client.
func Init(dbPath string) error {
	mu.Lock()
	defer mu.Unlock()
	_, err := ensureInitializedLocked(dbPath)
	return err
}

// StartPairing starts a WhatsApp Linked Devices session and returns an 8-character pairing code.
func StartPairing(dbPath string, phone string) (string, error) {
	digits := digitsOnly(phone)
	if len(digits) < 7 {
		return "", errors.New("enter a full phone number with country code")
	}

	mu.Lock()
	cli, err := ensureInitializedLocked(dbPath)
	if err != nil {
		mu.Unlock()
		return "", err
	}

	// Reset any existing or stale device registration so GetQRChannel / PairPhone starts clean.
	if cli.IsConnected() {
		cli.Disconnect()
	}
	if cli.Store.ID != nil {
		_ = cli.Store.Delete(context.Background())
	}
	freshDevice, err := container.GetFirstDevice(context.Background())
	if err != nil {
		mu.Unlock()
		return "", fmt.Errorf("reset whatsapp device: %w", err)
	}
	cli = createClientLocked(freshDevice)
	client = cli
	statusState = "pairing"
	lastErr = ""
	mu.Unlock()

	qrChan, err := cli.GetQRChannel(context.Background())
	if err != nil {
		return "", fmt.Errorf("init pairing channel: %w", err)
	}

	if err := cli.Connect(); err != nil {
		return "", fmt.Errorf("connect to WhatsApp: %w", err)
	}

	// Wait for the first QR handshake event so the noise socket is ready for PairPhone.
	timeout := time.NewTimer(20 * time.Second)
	defer timeout.Stop()

	ready := false
	for !ready {
		select {
		case evt, ok := <-qrChan:
			if !ok {
				return "", errors.New("WhatsApp pairing channel closed before handshake")
			}
			if evt.Event == "code" {
				ready = true
			} else if evt.Event != "" && evt.Event != "success" {
				return "", fmt.Errorf("WhatsApp pairing failed: %s", evt.Event)
			}
		case <-timeout.C:
			cli.Disconnect()
			return "", errors.New("timed out connecting to WhatsApp")
		}
	}

	// Drain remaining pairing events in background until success/timeout so PairSuccess settles.
	go func() {
		for evt := range qrChan {
			if evt.Event == "timeout" || evt.Event == "error" {
				mu.Lock()
				if client == cli && cli.Store.ID == nil {
					statusState = "none"
					lastErr = "pairing timed out — tap Start over to get a new code"
				}
				mu.Unlock()
			}
		}
	}()

	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	code, err := cli.PairPhone(ctx, digits, true, whatsmeow.PairClientChrome, "Chrome (Linux)")
	if err != nil {
		mu.Lock()
		lastErr = err.Error()
		mu.Unlock()
		return "", fmt.Errorf("request pairing code: %w", err)
	}
	return code, nil
}

// EnsureConnected connects the linked WhatsApp device if offline and waits until logged in.
func EnsureConnected(dbPath string) error {
	mu.Lock()
	cli, err := ensureInitializedLocked(dbPath)
	if err != nil {
		mu.Unlock()
		return err
	}
	if cli.Store.ID == nil {
		mu.Unlock()
		return errors.New("not_linked: WhatsApp is not linked on this phone")
	}
	alreadyReady := cli.IsConnected() && cli.IsLoggedIn()
	mu.Unlock()

	if alreadyReady {
		return nil
	}

	if !cli.IsConnected() {
		if err := cli.Connect(); err != nil {
			return fmt.Errorf("connect to WhatsApp: %w", err)
		}
	}

	if !cli.WaitForConnection(20 * time.Second) {
		return errors.New("timed out connecting to WhatsApp")
	}

	deadline := time.Now().Add(10 * time.Second)
	for !cli.IsLoggedIn() && time.Now().Before(deadline) {
		time.Sleep(150 * time.Millisecond)
	}
	if !cli.IsLoggedIn() {
		return errors.New("WhatsApp session did not finish authenticating")
	}
	return nil
}

// Send connects if needed and sends an end-to-end encrypted WhatsApp text message.
func Send(dbPath string, toE164 string, text string) (string, error) {
	sendMu.Lock()
	defer sendMu.Unlock()

	digits := digitsOnly(toE164)
	if len(digits) < 7 {
		return "", errors.New("invalid destination phone number")
	}

	if err := EnsureConnected(dbPath); err != nil {
		return "", err
	}

	mu.Lock()
	cli := client
	mu.Unlock()
	if cli == nil {
		return "", errors.New("WhatsApp client unavailable")
	}

	ctx, cancel := context.WithTimeout(context.Background(), 25*time.Second)
	defer cancel()

	checked, err := cli.IsOnWhatsApp(ctx, []string{"+" + digits})
	if err != nil {
		return "", fmt.Errorf("verify recipient on WhatsApp: %w", err)
	}
	var targetJID = checked
	found := false
	for _, entry := range targetJID {
		if entry.IsIn {
			found = true
			resp, sendErr := cli.SendMessage(ctx, entry.JID, &waE2E.Message{
				Conversation: proto.String(text),
			})
			if sendErr != nil {
				return "", fmt.Errorf("send WhatsApp message: %w", sendErr)
			}
			return resp.ID, nil
		}
	}
	if !found {
		return "", errors.New("not_on_whatsapp: that number is not on WhatsApp")
	}
	return "", errors.New("send WhatsApp message failed")
}

// Disconnect closes the active WebSocket without removing paired credentials.
func Disconnect() {
	mu.Lock()
	cli := client
	if cli != nil && cli.Store.ID != nil {
		statusState = "disconnected"
	}
	mu.Unlock()
	if cli != nil {
		cli.Disconnect()
	}
}

// Logout unlinks this device from WhatsApp and deletes stored local keys.
func Logout(dbPath string) error {
	mu.Lock()
	cli, err := ensureInitializedLocked(dbPath)
	mu.Unlock()
	if err != nil {
		return err
	}

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	if cli.IsConnected() && cli.Store.ID != nil {
		_ = cli.Logout(ctx)
	} else {
		cli.Disconnect()
	}
	if cli.Store != nil {
		_ = cli.Store.Delete(context.Background())
	}

	mu.Lock()
	defer mu.Unlock()
	fresh, err := container.GetFirstDevice(context.Background())
	if err == nil {
		client = createClientLocked(fresh)
	} else {
		client = nil
	}
	statusState = "none"
	lastErr = ""
	return nil
}

// StatusJson returns a JSON snapshot of the local WhatsApp Linked Devices state.
func StatusJson(dbPath string) string {
	mu.Lock()
	if client == nil && dbPath != "" {
		_, _ = ensureInitializedLocked(dbPath)
	}
	cli := client
	state := statusState
	errMsg := lastErr
	mu.Unlock()

	linked := cli != nil && cli.Store != nil && cli.Store.ID != nil
	connected := cli != nil && cli.IsConnected() && cli.IsLoggedIn()
	jid := ""
	if linked {
		jid = cli.Store.ID.String()
		if connected {
			state = "connected"
		} else if state == "none" {
			state = "disconnected"
		}
	} else if state != "pairing" && state != "logged_out" {
		state = "none"
	}

	out, _ := json.Marshal(statusPayload{
		Linked:    linked,
		Connected: connected,
		Status:    state,
		Jid:       jid,
		LastError: errMsg,
	})
	return string(out)
}
