# Quadlet Makefiles

The deployment operator manages one or more **deployment instances** on a deployment host, selecting a **release** for each.

## Language

**Application checkout**:
The managed Git clone of the application repository from which a **source revision** is selected and a **release** is built, separate from the deployment repository.
_Avoid_: Source checkout, working tree

**Source revision**:
The application commit from which a **release** is built.

**Build generation**:
The number that distinguishes successive complete builds of the same **source revision**.

**Release**:
The complete set of application images from one build, identified by its **source revision** and **build generation**.

**Deployment instance**:
An independently managed copy of an application under one deployment user on a host. Each has its own **registration**, runtime configuration and resources, and can use the same **release** as another copy.
_Avoid_: Node, slot, tenant, environment

**Instance name**:
The optional name that distinguishes a **deployment instance** from others of the same application. The default **deployment instance** is unnamed.
_Avoid_: Profile, env, node, alias

**Instance lock**:
Exclusive access that prevents conflicting operations on one **deployment instance** while allowing others to operate independently.
_Avoid_: Deployment mutation lock, global lock

**Shared repository lock**:
Exclusive access that coordinates changes to the **application checkout**, local images and **build generation** records across **deployment instances** of the same application.
_Avoid_: Deployment mutation lock, checkout lock, global lock

**Registration**:
The installed unit definitions that associate a selected **release** with the entry unit and workloads of one **deployment instance**. A registration can be stopped and can be enabled or disabled for startup at boot.

**Deployment member**:
A systemd unit managed as part of a **deployment instance**, including its entry unit. A member can have a corresponding Podman resource, such as a container that uses an image from the selected **release**.

**Registered image**:
The image selected for a container by the installed **registration**. A container can have a **registered image** before its first start and between scheduled runs.

**Observed image**:
The image from which an existing deployment container was created, identified by its image ID.

**Application readiness**:
The ability of the application's configured health or readiness endpoint to return its expected response, verified independently of service startup.

**Effective Quadlet settings**:
The settings that apply to a deployment definition after combining it with its applicable operator and deployment drop-ins, including overrides and resets.

**Runtime env file**:
The host-local, restricted-access environment file outside both repositories that supplies runtime configuration and secrets to one **deployment instance**.
_Avoid_: `production.env`, private env file

**External database**:
A database server outside the container lifecycle of a **deployment instance**. The application connects through that instance's **effective Quadlet settings** and **runtime env file**.
_Avoid_: Remote database, hosted database, shared database
