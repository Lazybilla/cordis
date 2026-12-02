#Design Ramblings (Concept Doc)

This is the design document in terms of building cordis 

Reading through the Problem statement I've few questions I need to resolve/make assumptions about before I start building 

This is our objective 
```
Build a small real-time chat application in Elixir using Phoenix, LiveView, and Ecto that demonstrates your understanding of OTP concepts, persistence, and reactive UI updates. 
```

Okay Now with that in Mind 

Below are the features we need to incorporate in out application 

Features :- 


#1 :- 

```
On Load
List all users 
```

I can see that When I open this application I can see a list of users onlines with thier names but this doesn't tell me if the interactions are 1:1 private chat windows to talk or groups that user can see or join ? 

This doesn't tell me enough 

Assumption #1 :-

I'm gonna make a tab for users with thier respective name and thier online/offline status

Another tab for chat where user can see the chat and join them with a name
this is where the user can join . side nav bar which is collapsible 

Multiple users can share the same name , We generate the Internal UUID. 
Each user would have a different light color just to know whos who

 #2 :- 
```
Each user’s online/offline status 
```
Where should we display it ? I'm thinking if its only there when the user loads the app or something that visible in chat window with a small green/grey dot to denote online/offline status.

Assumption #2 :- 

A seperate tab is fine for all users 
A user entering a chat with a name is mandatory for its online/offline status to be shown. 


#3 :- 

```
A visitor can enter a name to join the chat (no authentication required) 

If the user doesn’t exist, create it 

Once joined, they enter a shared chat room with all other users online 
```

So The question here is how would i know uniqueness of a user, is a session cookie we keep or is it name ? 

Since it's clarified theres no authentication, no way of knowing the user ? 

Plus the problem statement doesn't tell us if this allows us to create rooms ? it tells us there's a shared chat room with all users


Assumption #3 :- 

single shared room for now, Design would encapsulate the potential to create many later but we would create on as soon as any user joins it


#4 :- 

```
Show all past chat messages 

Show all users and their online/offline status 

Allow sending new messages that appear for all users and persisted in Postgres 
```

So for persisting all the chat messages we need to create a chat room table for the users 

Basically the relation looks like 

Room has many Message

User has many Message 

Message belongs to User,Room

When a user join a chat room with a name (required)
it session has to be stored in a browser with that name to it knows who that user is and send it's online heartbeat (Phoenix.Presence ?)

So we need a bidirectional socket connection for this hearbeat triggering 

For messages should be stored in a chat room table (Design pending of those tables)
and some mechanism of triggering those. along with heartbeat 

Messages should be paginated with "load more" in the UI