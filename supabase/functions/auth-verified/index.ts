const page =
  "Verified Successfully\n\nYour email is confirmed. You may now return to the Mistake Log app and sign in.\n";

Deno.serve((request) => {
  if (request.method !== "GET") {
    return new Response("Method not allowed", {
      status: 405,
      headers: { "allow": "GET", "content-type": "text/plain; charset=utf-8" },
    });
  }

  const errorCode = new URL(request.url).searchParams.get("error");
  const errorDescription = new URL(request.url).searchParams.get(
    "error_description",
  );
  if (errorCode || errorDescription) {
    return new Response(
      "Email verification could not be completed. Request a new verification email and try again.",
      {
        status: 400,
        headers: {
          "content-type": "text/plain; charset=utf-8",
          "cache-control": "no-store",
        },
      },
    );
  }

  return new Response(page, {
    headers: {
      "content-type": "text/plain; charset=utf-8",
      "cache-control": "no-store",
      "x-content-type-options": "nosniff",
    },
  });
});
