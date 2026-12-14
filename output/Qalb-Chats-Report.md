# Qalb Chats | Privacy and local testing report

14 December 2026 · Android and iOS · Local prototype

Keep testing locally with fictional messages. Prioritize a separate chat PIN for each account. Today, anyone who can pass the phone’s unlock prompt can read the signed-in user’s chats.

## What works today

**Accounts**  
Users can register, sign in and reset a password with a recovery code. Usernames are unique on this device. Passwords allow 6–128 characters.

**Sudoku and Chats**  
Sudoku opens after sign-in and saves progress per account. The visible Chats tab requests device authentication. Leaving Chats or losing focus locks the inbox and clears unsent drafts.

**Messaging**  
Users can opt into invitations, accept contacts and block them. Accepted contacts on the same phone can exchange messages. The inbox uses platform secure storage. It has no cross-device delivery or end-to-end encryption.

## Proposed changes and open decisions

**Account PIN**  
Ask each user to set and confirm a four-digit PIN before first opening Chats. Limit failed attempts and require account verification for a reset. Test that another account’s PIN cannot unlock the inbox.

**Chat access**  
Keep the Chats button visible and preserve one-tap return to Sudoku. The proposed secret Sudoku sequence is outside the current scope.

**Age checks**  
An 18+ checkbox records a claim. A parental checkbox alone cannot confirm who agreed. DigiLocker and World ID are ideas for later review. Neither is integrated. Assess eligibility, data collection and retention before choosing.

**Cloud and privacy**  
The AWS development stack and encryption experiment are separate from the app. Before network testing, verify key storage, identity checks, recovery and device revocation. Keep message previews private by default.

## Verification

**Completed**  
All 32 Flutter tests passed and static analysis found no issues. The debug build previously launched on a connected Android phone.

**Still to test**  
On Android and iOS, cancel authentication, switch apps with a draft open and inspect the recent-app preview. Confirm no conversation appears before unlock and measure how quickly the keyboard disappears.
