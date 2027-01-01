-- The last 4 digits of the mobile the money came from, '' when the message has none. From InstaPay to a
-- wallet each side gets a transaction number of its own, and the mobile is what the customer knows.
ALTER TABLE transfers ADD COLUMN from_last4 TEXT NOT NULL DEFAULT '';
