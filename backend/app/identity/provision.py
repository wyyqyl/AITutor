import argparse
import asyncio

from app.database import open_engine
from app.identity.access import grant_membership, has_administrator, lock_registration
from app.identity.firebase import FirebaseIdentity
from app.settings import Settings


async def provision(
    settings: Settings, *, email: str | None = None, uid: str | None = None
) -> None:
    if settings.identity_mode != "firebase":
        raise ValueError("Configure Firebase identity before approving a parent.")
    firebase = FirebaseIdentity(settings)
    try:
        uid = await firebase.parent_uid(email, uid)
    finally:
        firebase.close()

    engine = open_engine(settings)
    try:
        async with engine.begin() as connection:
            await lock_registration(connection)
            await grant_membership(
                connection, uid, administrator=not await has_administrator(connection)
            )
    finally:
        await engine.dispose()


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Approve a verified Firebase parent and create their family workspace."
    )
    account = parser.add_mutually_exclusive_group(required=True)
    account.add_argument("--email", help="Verified Firebase parent email address")
    account.add_argument("--uid", help="Firebase parent user ID")
    args = parser.parse_args()
    asyncio.run(
        provision(Settings.from_environment(), email=args.email, uid=args.uid),
        loop_factory=asyncio.SelectorEventLoop,
    )
    print("Parent membership is ready.")


if __name__ == "__main__":
    main()
