"""Who has the lab, and until when.

The lab is one world, and two runs at once spoil each other: one resets while
the other is halfway through a request. So a shared lab is taken before it is
used. A lease has a holder, a reason and an end, and the lab goes back to its
snapshot when the lease does, whether it was given back or simply ran out. The
next holder never inherits what the last one left.

The commands that change the lab ask for the lease; the reads do not, so anyone
can look at who has it. The services themselves cannot ask: the app talks to
them directly. The lease is an agreement between the lab's users, not a lock on
the doors.

The lease lives in a file beside the state, so a restarted control plane still
knows who has the lab, and still has the cleaning to finish.
"""

from __future__ import annotations

import json
import secrets
import threading
import time
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Any, Callable

DEFAULT_MINUTES = 60
LONGEST_MINUTES = 8 * 60
#: How long a failed cleaning waits before it is tried again.
RETRY_SECONDS = 60


class LeaseError(RuntimeError):
    """The lab is somebody else's, or nobody's: a refusal, in words."""


@dataclass
class Lease:
    id: str
    holder: str
    purpose: str
    taken: float
    until: float

    def public(self, now: float) -> dict[str, Any]:
        """What anyone may read: never the id, which is what opens the lab."""
        return {
            "holder": self.holder,
            "purpose": self.purpose,
            "minutesLeft": max(0, round((self.until - now) / 60)),
        }


class LeaseBook:
    """The one lease of a lab, and the cleaning between two of them."""

    def __init__(
        self,
        path: Path,
        clean: Callable[[], Any],
        *,
        clock: Callable[[], float] = time.time,
    ) -> None:
        self._path = path
        self._clean = clean
        self._clock = clock
        self._lock = threading.RLock()
        self._lease: Lease | None = None
        self._dirty = False
        self._failure = ""
        self._retry_at = 0.0
        self._cleaning = False
        self._load()

    # -- the file

    def _load(self) -> None:
        if not self._path.exists():
            return
        try:
            stored = json.loads(self._path.read_text(encoding="utf-8"))
            lease = stored.get("lease")
            self._lease = Lease(**lease) if lease else None
            self._dirty = bool(stored.get("dirty"))
        except (OSError, ValueError, TypeError, AttributeError):
            # Nobody can prove who had it: clean it, and let the next one in.
            self._lease, self._dirty = None, True

    def _save(self) -> None:
        self._path.parent.mkdir(parents=True, exist_ok=True)
        temporary = self._path.with_suffix(".tmp")
        temporary.write_text(
            json.dumps(
                {
                    "lease": asdict(self._lease) if self._lease else None,
                    "dirty": self._dirty,
                }
            )
            + "\n",
            encoding="utf-8",
        )
        temporary.chmod(0o600)
        temporary.replace(self._path)

    # -- what the holders ask

    def status(self) -> dict[str, Any]:
        with self._lock:
            state = (
                "taken"
                if self._lease
                else "cleaning"
                if self._dirty
                else "free"
            )
            answer: dict[str, Any] = {"state": state}
            if self._lease:
                answer.update(self._lease.public(self._clock()))
            if self._failure:
                answer["lastCleaningFailed"] = self._failure
            return answer

    def take(self, holder: str, minutes: int, purpose: str = "") -> dict[str, Any]:
        holder = holder.strip()
        if not holder:
            raise LeaseError("say who takes the lab")
        if not 1 <= minutes <= LONGEST_MINUTES:
            raise LeaseError(f"a lease lasts from 1 to {LONGEST_MINUTES} minutes")
        with self._lock:
            now = self._clock()
            if self._lease and self._lease.until > now:
                held = self._lease.public(now)
                raise LeaseError(
                    f"{held['holder']} has the lab for {held['minutesLeft']} more "
                    f"minutes{': ' + held['purpose'] if held['purpose'] else ''}"
                )
            if self._lease or self._dirty:
                raise LeaseError("the lab is being put back: try again shortly")
            self._lease = Lease(
                id=secrets.token_urlsafe(18),
                holder=holder,
                purpose=purpose.strip(),
                taken=now,
                until=now + minutes * 60,
            )
            self._save()
            return {"lease": self._lease.id, **self._lease.public(now)}

    def extend(self, lease_id: str, minutes: int) -> dict[str, Any]:
        with self._lock:
            lease = self.require(lease_id)
            now = self._clock()
            until = now + minutes * 60
            if minutes < 1 or until - lease.taken > LONGEST_MINUTES * 60:
                raise LeaseError(
                    f"one lease never passes {LONGEST_MINUTES} minutes in all"
                )
            lease.until = max(lease.until, until)
            self._save()
            return lease.public(now)

    def release(self, lease_id: str) -> dict[str, Any]:
        with self._lock:
            self.require(lease_id)
            self._give_up()
            return self.status()

    def require(self, lease_id: str) -> Lease:
        """The current lease, if [lease_id] is its key; a refusal otherwise."""
        with self._lock:
            now = self._clock()
            if self._lease is None or self._lease.until <= now:
                raise LeaseError(
                    "nobody has the lab: take it first with "
                    "'testlab.py lease take <who>'"
                )
            if not secrets.compare_digest(
                self._lease.id.encode(), lease_id.encode()
            ):
                held = self._lease.public(now)
                raise LeaseError(
                    f"{held['holder']} has the lab for {held['minutesLeft']} "
                    "more minutes"
                )
            return self._lease

    # -- the cleaning

    def _give_up(self) -> None:
        self._lease, self._dirty = None, True
        self._retry_at = 0.0
        self._save()

    def tick(self) -> None:
        """End a lease that ran out, and put the lab back when one ended.

        The cleaning takes a minute or two, so it runs without the lock: the
        status keeps answering, and `take` says what is going on.
        """
        with self._lock:
            now = self._clock()
            if self._lease and self._lease.until <= now:
                self._give_up()
            if not self._dirty or self._cleaning or now < self._retry_at:
                return
            self._cleaning = True
        failure = ""
        try:
            self._clean()
        except Exception as error:  # noqa: BLE001 - kept, said and retried
            # The end of the message: a tool that failed says why last.
            failure = f"{type(error).__name__}: {str(error)[-300:]}"
        with self._lock:
            self._cleaning = False
            self._failure = failure
            if failure:
                self._retry_at = self._clock() + RETRY_SECONDS
            else:
                self._dirty = False
                self._save()
